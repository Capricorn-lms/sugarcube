# RL2MIP - Ratings Light -> MusicIP bridge for Lyrion Music Server
#
# Copyright (C) 2026 Capricorn
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version. See LICENSE.txt.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
#
# What it does
#   - Ratings: sends every rating change to MusicIP (api/setRating), right
#     away via the Ratings Light event "ratingslight changedrating".
#   - Catch-up: every few minutes it also looks at tracks_persistent for
#     ratings (lastRated) and plays (lastPlayed) newer than the last run, so
#     album ratings, imports or missed events reach MusicIP as well.
#   - Plays: play count and last played time (api/setPlayCount,
#     api/setLastPlayed), taken from LMS's own statistics.
#   - Several MusicIP ports at once (e.g. 10002 and 10003), each with its
#     own queue. If MusicIP is not reachable the queue waits and retries.
#   - Full sync from the settings page.
#   - api/flush (1.1): only the first port by default. A flush makes MusicIP
#     write its database file. With two MusicIP instances on one database
#     (e.g. 10002 and 10003) only one should write it, otherwise one can
#     overwrite the other's newer state. TrackStat/CustomScan also flushes
#     one port. Note: LMS checks MusicIP's cache id every two minutes and
#     starts a rescan when it has changed (at most once per MusicIP rescan
#     interval), see Slim::Plugin::MusicMagic::Plugin.
# Rating scale for MusicIP: stars = floor((rating + 10) / 20), the same
# conversion TrackStat uses (10 -> 1 star, 1..9 -> 0, 20 -> 1, 100 -> 5).

package Plugins::RL2MIP::Plugin;

use strict;
use base qw(Slim::Plugin::Base);

use POSIX qw(floor);
use URI::Escape qw(uri_escape uri_escape_utf8);
use Slim::Utils::Log;
use Slim::Utils::Prefs;
use Slim::Utils::Timers;
use Slim::Networking::SimpleAsyncHTTP;
use Slim::Control::Request;

my $log = Slim::Utils::Log->addLogCategory(
    {
        'category'     => 'plugin.rl2mip',
        'defaultLevel' => 'WARN',
        'description'  => 'PLUGIN_RL2MIP',
    }
);

my $prefs = preferences('plugin.rl2mip');

use constant RETRY_SECS   => 60;     # wait after MusicIP did not answer
use constant PLAY_DELAY   => 45;     # catch-up this long after a new song starts
use constant MAX_QUEUE    => 500000; # safety limit per port

# per port: { order => [keys], jobs => {key => job}, busy, down, dirty,
#             sent, failed, lastError, lastOk }
my %queues;
my %lastSent;            # "port|type|song" => value, avoids duplicate sends
my @fullRows;            # rows still to be fed during a full sync
my $fullTotal = 0;
use constant LASTSENT_MAX => 20000;   # memory cap for %lastSent
use constant FEED_CHUNK   => 500;     # full sync: rows per step
use constant FEED_LOW     => 200;     # full sync: feed when queues are below this

sub getDisplayName { return 'PLUGIN_RL2MIP'; }

sub initPlugin {
    my $class = shift;
    $class->SUPER::initPlugin(@_);

    $prefs->init(
        {
            host            => '127.0.0.1',
            ports           => '10002,10003',
            timeout         => 15,
            export_ratings  => 1,
            export_plays    => 1,
            catchup_minutes => 5,
            flush           => 1,    # 0 = never, 1 = first port only, 2 = all ports
            path_lms        => '',
            path_mip        => '',
            last_rated_sync  => time(),
            last_played_sync => time(),
        }
    );

    # 1.1.2: the settings field used to be called "host", which LMS also
    # uses for the address of its own web page (e.g. "localhost:9000").
    # Saving the page could store that. Repair it once.
    my $h = $prefs->get('host');
    if ( !defined $h || $h eq '' || $h =~ /:/ ) {
        $log->warn("host '" . ( defined $h ? $h : '' ) . "' is not a MusicIP host name, reset to 127.0.0.1")
          if defined $h && $h ne '';
        $prefs->set( 'host', '127.0.0.1' );
    }

    if (main::WEBUI) {
        require Plugins::RL2MIP::Settings;
        Plugins::RL2MIP::Settings->new;
    }

    Slim::Control::Request::subscribe( \&ratingChanged,
        [ ['ratingslight'], ['changedrating'] ] );
    Slim::Control::Request::subscribe( \&newSong,
        [ ['playlist'], ['newsong'] ] );

    scheduleCatchup(60);
    $log->info("RL2MIP started, ports " . $prefs->get('ports'));
}

sub shutdownPlugin {
    Slim::Control::Request::unsubscribe( \&ratingChanged );
    Slim::Control::Request::unsubscribe( \&newSong );
    Slim::Utils::Timers::killTimers( undef, \&catchup );
}

# ---------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------

sub portsFrom {
    my $text = shift;
    my %seen;
    return grep { /^\d+$/ && $_ > 0 && $_ < 65536 && !$seen{$_}++ }
      split /[,;\s]+/, ( defined $text ? $text : '' );
}

sub ports { return portsFrom( $prefs->get('ports') ); }

# should this port get api/flush after changes?
sub flushPort {
    my $port = shift;
    my $mode = $prefs->get('flush');
    $mode = 1 unless defined $mode && $mode =~ /^[012]$/;
    return 0 if $mode == 0;
    return 1 if $mode == 2;
    my @p = ports();
    return ( @p && $p[0] == $port ) ? 1 : 0;
}

sub mipStars {
    my $r = shift || 0;
    return 0 if $r <= 0;
    $r = 100 if $r > 100;
    return floor( ( $r + 10 ) / 20 );
}

# LMS file URL -> song parameter for MusicIP (same form as TrackStat)
sub mipSong {
    my $url = shift;
    return undef unless defined $url && $url =~ /^file:/i;
    my $path = Slim::Utils::Misc::pathFromFileURL($url);
    return undef unless defined $path && $path ne '';

    my ( $from, $to ) = ( $prefs->get('path_lms'), $prefs->get('path_mip') );
    if ( defined $from && $from ne '' && defined $to ) {
        my $p = $path;
        ( my $f = $from ) =~ s#\\#/#g;
        $p =~ s#\\#/#g;
        if ( lc( substr( $p, 0, length $f ) ) eq lc $f ) {
            $path = $to . substr( $p, length $f );
        }
    }
    $path =~ s#\\#/#g;
    return utf8::is_utf8($path) ? uri_escape_utf8($path) : uri_escape($path);
}

sub enqueue {
    my ( $type, $url, $value, $force ) = @_;
    my $song = mipSong($url);
    if ( !defined $song ) {
        main::DEBUGLOG && $log->is_debug && $log->debug("skipped (no local file): $url");
        return 0;
    }
    $value = 0 unless defined $value;
    my $n = 0;
    foreach my $port ( ports() ) {
        my $id = "$port|$type|$song";
        next if !$force && defined $lastSent{$id} && $lastSent{$id} eq $value;
        my $q = $queues{$port} ||= { order => [], jobs => {}, sent => 0, failed => 0 };
        my $key = "$type|$song";
        if ( !exists $q->{jobs}{$key} ) {
            if ( @{ $q->{order} } >= MAX_QUEUE ) {
                $log->warn("queue for port $port full, dropping $type for $url");
                next;
            }
            push @{ $q->{order} }, $key;
        }
        $q->{jobs}{$key} = { type => $type, song => $song, value => $value };
        $n++;
        work($port);
    }
    return $n;
}

sub apiURL {
    my ( $port, $job ) = @_;
    my $h    = $prefs->get('host');
    $h = '127.0.0.1' if !defined $h || $h eq '' || $h =~ /:/;
    my $base = 'http://' . $h . ":$port/api/";
    return $base . 'flush' if $job->{type} eq 'flush';
    return $base . "setRating?song=$job->{song}&rating=$job->{value}"
      if $job->{type} eq 'rating';
    return $base . "setPlayCount?song=$job->{song}&count=$job->{value}"
      if $job->{type} eq 'count';
    return $base . "setLastPlayed?song=$job->{song}&time=$job->{value}";
}

# one request at a time per port
sub work {
    my $port = shift;
    my $q = $queues{$port} or return;
    return if $q->{busy} || $q->{down};

    my ( $key, $job );
    if ( @{ $q->{order} } ) {
        $key = shift @{ $q->{order} };
        $job = delete $q->{jobs}{$key};
        return work($port) unless $job;
    }
    elsif ( $q->{dirty} && flushPort($port) ) {
        $job = { type => 'flush' };
    }
    else {
        return;
    }

    $q->{busy} = 1;
    my $url = apiURL( $port, $job );
    main::DEBUGLOG && $log->is_debug && $log->debug("calling $url");

    Slim::Networking::SimpleAsyncHTTP->new(
        sub {
            my $http = shift;
            my $res = $http->content;
            $res = '' unless defined $res;
            $res =~ s/\s+//g;
            $q->{busy}   = 0;
            $q->{lastOk} = time();
            if ( $job->{type} eq 'flush' ) {
                $q->{dirty} = 0;
                $q->{flushes}++;
                main::INFOLOG && $log->is_info && $log->info("port $port: flush done");
            }
            elsif ( $res ne '' && $res =~ /^\d+$/ && $res > 0 ) {
                %lastSent = () if scalar( keys %lastSent ) > LASTSENT_MAX;
                $lastSent{"$port|$job->{type}|$job->{song}"} = $job->{value};
                $q->{sent}++;
                $q->{dirty} = 1 if flushPort($port);
            }
            else {
                # MusicIP answered but did not accept it (e.g. unknown song)
                $q->{failed}++;
                $q->{lastError} = "MusicIP $port: '$res' for $job->{type} $job->{song}";
                $log->warn( $q->{lastError} );
            }
            work($port);
        },
        sub {
            my ( $http, $error ) = @_;
            $q->{busy} = 0;
            $q->{down} = 1;
            $q->{lastError} = "MusicIP $port not reachable: " . ( $error || '?' );
            # put the job back in front and try again later
            if ( $job->{type} ne 'flush' ) {
                my $k = "$job->{type}|$job->{song}";
                if ( !exists $q->{jobs}{$k} ) {
                    unshift @{ $q->{order} }, $k;
                    $q->{jobs}{$k} = $job;
                }
            }
            $log->warn( $q->{lastError} . ", retry in " . RETRY_SECS . " s" );
            Slim::Utils::Timers::setTimer( undef, time() + RETRY_SECS,
                sub { $q->{down} = 0; work($port); } );
        },
        { timeout => $prefs->get('timeout') || 15 },
    )->get($url);
}

# ---------------------------------------------------------------------
# events
# ---------------------------------------------------------------------

sub ratingChanged {
    my $request = shift;
    return unless $prefs->get('export_ratings');
    my $url     = $request->getParam('_url');
    my $percent = $request->getParam('_ratingpercent');
    return unless defined $url;
    main::INFOLOG && $log->is_info && $log->info("rating $percent for $url");
    enqueue( 'rating', $url, mipStars($percent) );
}

sub newSong {
    return unless $prefs->get('export_plays');
    scheduleCatchup(PLAY_DELAY);
}

sub scheduleCatchup {
    my $secs = shift;
    Slim::Utils::Timers::killTimers( undef, \&catchup );
    Slim::Utils::Timers::setTimer( undef, time() + $secs, \&catchup );
}

sub hasColumn {
    my ( $dbh, $col ) = @_;
    my $ok = 0;
    eval {
        my $sth = $dbh->prepare('PRAGMA table_info(tracks_persistent)');
        $sth->execute;
        while ( my $r = $sth->fetchrow_arrayref ) { $ok = 1 if lc $r->[1] eq lc $col }
        $sth->finish;
    };
    return $ok;
}

sub catchup {
    my $minutes = $prefs->get('catchup_minutes') || 5;
    if ( Slim::Music::Import->stillScanning ) {
        scheduleCatchup(60);
        return;
    }
    eval {
        my $dbh = Slim::Schema->dbh;

        if ( $prefs->get('export_ratings') && hasColumn( $dbh, 'lastRated' ) ) {
            my $since = $prefs->get('last_rated_sync') || 0;
            my $rows  = $dbh->selectall_arrayref(
                'SELECT tracks.url, tracks_persistent.rating, tracks_persistent.lastRated '
                  . 'FROM tracks_persistent JOIN tracks ON tracks.urlmd5 = tracks_persistent.urlmd5 '
                  . 'WHERE tracks_persistent.lastRated > ? ORDER BY tracks_persistent.lastRated',
                undef, $since ) || [];
            my $max = $since;
            foreach my $r (@$rows) {
                enqueue( 'rating', $r->[0], mipStars( $r->[1] ) );
                $max = $r->[2] if $r->[2] > $max;
            }
            $prefs->set( 'last_rated_sync', $max );
            main::INFOLOG && $log->is_info && @$rows && $log->info( 'catch-up ratings: ' . scalar @$rows );
        }

        if ( $prefs->get('export_plays') ) {
            my $since = $prefs->get('last_played_sync') || 0;
            my $rows  = $dbh->selectall_arrayref(
                'SELECT tracks.url, tracks_persistent.playCount, tracks_persistent.lastPlayed '
                  . 'FROM tracks_persistent JOIN tracks ON tracks.urlmd5 = tracks_persistent.urlmd5 '
                  . 'WHERE tracks_persistent.lastPlayed > ? ORDER BY tracks_persistent.lastPlayed',
                undef, $since ) || [];
            my $max = $since;
            foreach my $r (@$rows) {
                enqueue( 'count', $r->[0], $r->[1] ) if $r->[1];
                enqueue( 'last',  $r->[0], $r->[2] );
                $max = $r->[2] if $r->[2] > $max;
            }
            $prefs->set( 'last_played_sync', $max );
            main::INFOLOG && $log->is_info && @$rows && $log->info( 'catch-up plays: ' . scalar @$rows );
        }
    };
    $log->error("catch-up failed: $@") if $@;
    scheduleCatchup( $minutes * 60 );
}

# ---------------------------------------------------------------------
# full sync: all rated tracks (and, if enabled, all played tracks)
# Unrated tracks are not sent, so ratings that exist only in MusicIP stay.
# ---------------------------------------------------------------------

sub startFullSync {
    return 0 if @fullRows;
    eval {
        my $dbh  = Slim::Schema->dbh;
        my $rows = $dbh->selectall_arrayref(
            'SELECT tracks.url, tracks_persistent.rating, tracks_persistent.playCount, tracks_persistent.lastPlayed '
              . 'FROM tracks_persistent JOIN tracks ON tracks.urlmd5 = tracks_persistent.urlmd5 '
              . 'WHERE tracks.audio = 1 AND (tracks_persistent.rating > 0 OR tracks_persistent.lastPlayed > 0)'
        ) || [];
        @fullRows  = @$rows;
        $fullTotal = scalar @fullRows;
        $log->warn("full sync started: $fullTotal tracks");
    };
    $log->error("full sync failed: $@") if $@;
    feedFullSync();
    return $fullTotal;
}

# feeds the queues in small steps so memory stays low
sub feedFullSync {
    Slim::Utils::Timers::killTimers( undef, \&feedFullSync );
    return unless @fullRows;
    my $busy = 0;
    foreach my $port ( ports() ) {
        my $q = $queues{$port};
        $busy = 1 if $q && @{ $q->{order} } >= FEED_LOW;
    }
    if ( !$busy ) {
        foreach my $r ( splice( @fullRows, 0, FEED_CHUNK ) ) {
            if ( $prefs->get('export_ratings') && $r->[1] && $r->[1] > 0 ) {
                enqueue( 'rating', $r->[0], mipStars( $r->[1] ), 1 );
            }
            if ( $prefs->get('export_plays') && $r->[3] && $r->[3] > 0 ) {
                enqueue( 'count', $r->[0], $r->[2], 1 ) if $r->[2];
                enqueue( 'last', $r->[0], $r->[3], 1 );
            }
        }
        $log->warn('full sync: all tracks queued') unless @fullRows;
    }
    Slim::Utils::Timers::setTimer( undef, time() + 2, \&feedFullSync ) if @fullRows;
}

sub status {
    my @s;
    foreach my $port ( ports() ) {
        my $q = $queues{$port} || {};
        push @s,
          {
            port      => $port,
            waiting   => scalar @{ $q->{order} || [] },
            sent      => $q->{sent} || 0,
            failed    => $q->{failed} || 0,
            state     => ( $q->{down} ? 'down' : 'ok' ),
            flushes   => $q->{flushes} || 0,
            flush     => flushPort($port),
            lastError => $q->{lastError} || '',
            lastOk    => $q->{lastOk} ? scalar localtime( $q->{lastOk} ) : '',
          };
    }
    return { ports => \@s, fullLeft => scalar @fullRows, fullTotal => $fullTotal };
}

1;
