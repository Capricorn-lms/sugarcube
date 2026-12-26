# Original: SugarCube by Charles Parker, Copyright 2008-2021, GPL v3.0.
# ---------------------------------------------------------------------
# MODIFIED VERSION
# Based on SugarCube 6.01 by Charles Parker (GPL v3).
# Modifications Copyright (C) 2026 Capricorn
#   2026-12  v6.10  Smart Pick: rating-aware selection in MusicIP order,
#                   minimum stars, repeat guard, rated fallback, seed guard,
#                   bug fixes
#   2026-12  v6.11  tracks already in the playlist are not picked again
#   2026-12  v6.12  mood rhythm Fast/Slow, bridges, subsets, profiles,
#                   maximum stars, rating 10 = duplicate
#   2026-12  v6.13  two-anchor mode (rhythm without tags), drift guard,
#                   measurement
#   2026-12  v6.14  anchor mode returns to the anchor's surroundings
#   2026-12  v6.15  one candidate row per track (duplicate statistics rows)
#   2026-12  v6.16  settings page repaired, rhythm diagnostics in the log
#   2026-12  v6.17  rating source: automatic or LMS only (Ratings Light,
#                   from the 6.50 line); one log default level
#   2026-12  v6.18  stars as in TrackStat: floor((rating + 10) / 20);
#                   "rating 10 = duplicate" is a setting, off by default
#   2026-12  v6.19  version in the settings footer and in the log at start;
#                   links to the former spicefly.com removed
#   2026-12  v6.20  project moved to GitHub (Capricorn-lms/sugarcube)
#   2026-12  v8.0   fixes from AF's fork (skin-independent links, warnings),
#                   Vintage Mode moved up with warning, Spicefly name dropped
#   2026-12  v8.0.1 Live View: album/track buttons work again (player id fix)
#   2026-12  v8.0.3 tracks with umlauts etc. in their path; umlauts on the web pages
#   2026-12  v8.0.3 "More" in the Live View opens the album in the skin in use
# Details: CHANGELOG.md. Distributed at https://github.com/Capricorn-lms/sugarcube
# This modified version is released under the GNU General Public License
# v3.0 (full text in README.md), WITHOUT ANY WARRANTY.
# ---------------------------------------------------------------------

# Breakout contain all the database calls
#
# In Summary
# Go to MIP to get tracks
# From the response get all the metadata
# Drop into a database
# Change status to DROP based on our criteria if recent album etc
# Tracks remaining that arent status DROP are OK to use
# Queue up one of them depending on our criteria

package Plugins::SugarCube::Breakout;

use strict;
use base qw(Slim::Web::Settings);
use Plugins::SugarCube::Plugin;
use Slim::Utils::Prefs;
use Slim::Utils::Log;
use Slim::Utils::DateTime;
use File::Spec::Functions qw(:ALL);
use DBI qw(:sql_types);

# start of the "More" link, with the album name for the skin's own album view
sub _moreLink {
    my $name = defined $_[0] ? $_[0] : '';
    $name =~ s/&/&amp;/g;
    $name =~ s/"/&quot;/g;
    $name =~ s/</&lt;/g;
    $name =~ s/>/&gt;/g;
    return "<a data-name=\"$name\" ";
}

# same category and default level as in Plugin.pm (whichever file loads
# first registers it, so both must agree)
my $log = Slim::Utils::Log->addLogCategory(
    {
        'category'     => 'plugin.sugarcube',
        'defaultLevel' => 'WARN',
        'description'  => 'PLUGIN_SUGARCUBE',
    }
);

sub getDisplayName { return 'PLUGIN_SUGARCUBE'; }
my $prefs = preferences('plugin.SugarCube');

# Get a Random Track based on provided Genre
sub getRandom {
    my $client = shift;
    my $genre  = shift;
    my $scblockartist_always =
      $prefs->client($client)->get('scblockartist_always');
    my $scblockartist_alwaystwo =
      $prefs->client($client)->get('scblockartist_alwaystwo');
    my $scblockartist_alwaysthree =
      $prefs->client($client)->get('scblockartist_alwaysthree');

    my (
        $SCTRACKURL,   $CurrentArtist,   $CurrentTrack, $CurrentAlbum,
        $CurrentGenre, $CurrentAlbumArt, $FullAlbum
    );

    if ( $scblockartist_always eq "" ) {
        $scblockartist_always = 'Ignore Artist not Specified';
    }
    if ( $scblockartist_alwaystwo eq "" ) {
        $scblockartist_alwaystwo = 'Ignore Artist not Specified';
    }
    if ( $scblockartist_alwaysthree eq "" ) {
        $scblockartist_alwaysthree = 'Ignore Artist not Specified';
    }
    $log->debug(
"\nGet Random Track but block Artist $scblockartist_always plus $scblockartist_alwaystwo plus $scblockartist_alwaysthree"
    );

    my $dbh           = Slim::Schema->storage->dbh();
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    $genre                     = $dbh->quote($genre);
    $scblockartist_always      = $dbh->quote($scblockartist_always);
    $scblockartist_alwaystwo   = $dbh->quote($scblockartist_alwaystwo);
    $scblockartist_alwaysthree = $dbh->quote($scblockartist_alwaysthree);

    my $sql =
"SELECT tracks.url, contributors.name, tracks.title, albums.title, genres.name, tracks.coverid, tracks.album FROM albums INNER JOIN contributors ON (albums.contributor = contributors.id) INNER JOIN tracks ON (tracks.album = albums.id) INNER JOIN genre_track ON tracks.id = genre_track.track INNER JOIN genres ON genre_track.genre = genres.id WHERE genres.name = $genre AND contributors.name <> $scblockartist_always AND contributors.name <> $scblockartist_alwaystwo AND contributors.name <> $scblockartist_alwaysthree order by random() ASC limit 1";

    my $sth = $dbh->prepare($sql);
    $sth->execute();
    $sth->bind_col( 1, \$SCTRACKURL );
    $sth->bind_col( 2, \$CurrentArtist );
    $sth->bind_col( 3, \$CurrentTrack );
    $sth->bind_col( 4, \$CurrentAlbum );
    $sth->bind_col( 5, \$CurrentGenre );
    $sth->bind_col( 6, \$CurrentAlbumArt );
    $sth->bind_col( 7, \$FullAlbum );

    if ( $sth->fetch() ) {
        $SCTRACKURL = Slim::Utils::Unicode::utf8decode( $SCTRACKURL, 'utf8' );
        $CurrentArtist =
          Slim::Utils::Unicode::utf8decode( $CurrentArtist, 'utf8' );
        $CurrentTrack =
          Slim::Utils::Unicode::utf8decode( $CurrentTrack, 'utf8' );
        $CurrentAlbum =
          Slim::Utils::Unicode::utf8decode( $CurrentAlbum, 'utf8' );
        $CurrentGenre =
          Slim::Utils::Unicode::utf8decode( $CurrentGenre, 'utf8' );
        $CurrentAlbumArt =
          Slim::Utils::Unicode::utf8decode( $CurrentAlbumArt, 'utf8' );
        $FullAlbum = Slim::Utils::Unicode::utf8decode( $FullAlbum, 'utf8' );
    }

    $sth->finish();
    return (
        $SCTRACKURL,   $CurrentArtist,   $CurrentTrack, $CurrentAlbum,
        $CurrentGenre, $CurrentAlbumArt, $FullAlbum
    );
}

sub getalbum {
    my $client = shift;
    my $song   = shift;
    my $SCAlbum;

    my $dbh           = Slim::Schema->storage->dbh();
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    my $sth =
      $dbh->prepare('SELECT tracks.album FROM tracks WHERE tracks.url = ?');
    $sth->execute($song);
    $sth->bind_col( 1, \$SCAlbum );
    if ( $sth->fetch() ) {
        $SCAlbum = Slim::Utils::Unicode::utf8decode( $SCAlbum, 'utf8' );
    }
    $sth->finish();
    return ($SCAlbum);
}

sub getRealRandom {
    my $randomtrack;
    my $SCTitle;

    my $dbh           = Slim::Schema->storage->dbh();
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    my $sql = "SELECT tracks.url FROM tracks order by random() limit 1";

    my $sth = $dbh->prepare($sql);
    $sth->execute();
    $sth->bind_col( 1, \$randomtrack );
    if ( $sth->fetch() ) {
        $randomtrack = Slim::Utils::Unicode::utf8decode( $randomtrack, 'utf8' );
    }

    $sth->finish();
    return ($randomtrack);
}

# FreeStyle Mode Calls
# Select tracks between a year range
# SELECT tracks.url FROM tracks WHERE tracks.year >= "2004" AND tracks.year <="2009" order by random() limit 10
# Select supports file content type, normal (any) mp3 or flac
# Select Tracks ...Normal 0 tracks.secs >= 0 AND tracks.secs <= 18000
# Select Tracks ...Short 1 (5mins) tracks.secs >= 0 AND tracks.secs <= 300
# Select Tracks ...Long 2  (>5mins) tracks.secs >= 300 AND tracks.secs <= 18000

sub FSgetRealRandomSubsetYearRangeStrict {
    no warnings 'numeric';

    my $client = shift;

    my $sugarcube_startyear =
      $prefs->client($client)->get('sugarcube_startyear');
    my $sugarcube_endyear = $prefs->client($client)->get('sugarcube_endyear');

    if ( $sugarcube_startyear eq "" ) {
        $sugarcube_startyear = "1900";
    }
    if ( $sugarcube_endyear eq "" ) {
        $sugarcube_endyear = "2020";
    }

    my $sugarcube_filetype = $prefs->client($client)->get('sugarcube_filetype');

    if ( $sugarcube_filetype eq "" ) {
        $sugarcube_filetype = 0;    # Default Anything
    }

    my $sugarcube_fs_length =
      $prefs->client($client)->get('sugarcube_fs_length');    # Length of Track

    my $sugarcube_fs_length_low;
    my $sugarcube_fs_length_high;

    # Select Tracks ...Normal 0 tracks.secs >= 0 AND tracks.secs <= 18000
    if ( $sugarcube_fs_length eq "" || $sugarcube_fs_length == 0 ) {
        $sugarcube_fs_length_low  = '0';
        $sugarcube_fs_length_high = '18000';

# Select Tracks ...Short 1 (Block Intro Tracks) tracks.secs >= 60 AND tracks.secs <= 300
    }
    elsif ( $sugarcube_fs_length == 1 ) {
        $sugarcube_fs_length_low  = '60';
        $sugarcube_fs_length_high = '18000';

      # Select Tracks ...Short 2 (5mins) tracks.secs >= 0 AND tracks.secs <= 300
    }
    elsif ( $sugarcube_fs_length == 2 ) {
        $sugarcube_fs_length_low  = '0';
        $sugarcube_fs_length_high = '300';

  # Select Tracks ...Long 3 (>5mins) tracks.secs >= 300 AND tracks.secs <= 18000
    }
    elsif ( $sugarcube_fs_length == 3 ) {
        $sugarcube_fs_length_low  = '300';
        $sugarcube_fs_length_high = '18000';
    }

    my @myworkingset = ();

    my $dbh           = Slim::Schema->storage->dbh();
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    $sugarcube_startyear = $dbh->quote($sugarcube_startyear);
    $sugarcube_endyear   = $dbh->quote($sugarcube_endyear);

    $sugarcube_fs_length_low  = $dbh->quote($sugarcube_fs_length_low);
    $sugarcube_fs_length_high = $dbh->quote($sugarcube_fs_length_high);

    my $sql;

    if ( $sugarcube_filetype == 0 ) {   # Anything normal no file type filtering
        $sql =
"SELECT tracks.url FROM tracks WHERE tracks.year >= $sugarcube_startyear AND tracks.year <= $sugarcube_endyear AND tracks.secs >= $sugarcube_fs_length_low AND tracks.secs <= $sugarcube_fs_length_high order by random() limit 10";
    }
    elsif ( $sugarcube_filetype == 1 ) {    # mp3
        $sql =
"SELECT tracks.url FROM tracks WHERE tracks.year >= $sugarcube_startyear AND tracks.year <= $sugarcube_endyear AND tracks.secs >= $sugarcube_fs_length_low AND tracks.secs <= $sugarcube_fs_length_high AND tracks.content_type = 'mp3' order by random() limit 10";
    }
    elsif ( $sugarcube_filetype == 2 ) {    # flac
        $sql =
"SELECT tracks.url FROM tracks WHERE tracks.year >= $sugarcube_startyear AND tracks.year <= $sugarcube_endyear AND tracks.secs >= $sugarcube_fs_length_low AND tracks.secs <= $sugarcube_fs_length_high AND tracks.content_type = 'flac' order by random() limit 10";
    }

    my $sth = $dbh->prepare($sql);
    $sth->execute();

    my $array_ref = $sth->fetchall_arrayref();
    foreach my $row (@$array_ref) {
        push @myworkingset, my ($url) = @$row;
    }

    $sth->finish();
    return @myworkingset;
}

# Select tracks between a year range take into account where no year is set
# SELECT tracks.url FROM tracks WHERE (tracks.year >= "2009" AND tracks.year <="2009") OR tracks.year = '' order by random() limit 10
# Select supports file content type, normal (any) mp3 or flac
# Select Tracks ...Normal 0 tracks.secs >= 0 AND tracks.secs <= 18000
# Select Tracks ...Short 1 (5mins) tracks.secs >= 0 AND tracks.secs <= 300
# Select Tracks ...Long 2  (>5mins) tracks.secs >= 300 AND tracks.secs <= 18000
sub FSgetRealRandomSubsetYearRangeAny {
    no warnings 'numeric';

    my $client = shift;

    my $sugarcube_startyear =
      $prefs->client($client)->get('sugarcube_startyear');
    my $sugarcube_endyear = $prefs->client($client)->get('sugarcube_endyear');

    if ( $sugarcube_startyear eq "" ) {
        $sugarcube_startyear = "1900";
    }
    if ( $sugarcube_endyear eq "" ) {
        $sugarcube_endyear = "2020";
    }

    my $sugarcube_filetype = $prefs->client($client)->get('sugarcube_filetype');

    if ( $sugarcube_filetype eq "" ) {
        $sugarcube_filetype = 0;    # Default Anything
    }

    my $sugarcube_fs_length =
      $prefs->client($client)->get('sugarcube_fs_length');    # Length of Track

    my $sugarcube_fs_length_low;
    my $sugarcube_fs_length_high;

    # Select Tracks ...Normal 0 tracks.secs >= 0 AND tracks.secs <= 18000
    if ( $sugarcube_fs_length eq "" || $sugarcube_fs_length == 0 ) {
        $sugarcube_fs_length_low  = '0';
        $sugarcube_fs_length_high = '18000';

# Select Tracks ...Short 1 (Block Intro Tracks) tracks.secs >= 60 AND tracks.secs <= 300
    }
    elsif ( $sugarcube_fs_length == 1 ) {
        $sugarcube_fs_length_low  = '60';
        $sugarcube_fs_length_high = '18000';

      # Select Tracks ...Short 2 (5mins) tracks.secs >= 0 AND tracks.secs <= 300
    }
    elsif ( $sugarcube_fs_length == 2 ) {
        $sugarcube_fs_length_low  = '0';
        $sugarcube_fs_length_high = '300';

 # Select Tracks ...Long 3  (>5mins) tracks.secs >= 300 AND tracks.secs <= 18000
    }
    elsif ( $sugarcube_fs_length == 3 ) {
        $sugarcube_fs_length_low  = '300';
        $sugarcube_fs_length_high = '18000';
    }

    my @myworkingset  = ();
    my $dbh           = Slim::Schema->storage->dbh();
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    $sugarcube_startyear = $dbh->quote($sugarcube_startyear);
    $sugarcube_endyear   = $dbh->quote($sugarcube_endyear);

    $sugarcube_fs_length_low  = $dbh->quote($sugarcube_fs_length_low);
    $sugarcube_fs_length_high = $dbh->quote($sugarcube_fs_length_high);

    my $sql;

    if ( $sugarcube_filetype == 0 ) {   # Anything normal no file type filtering
        $sql =
"SELECT tracks.url FROM tracks WHERE (tracks.year >= $sugarcube_startyear AND tracks.year <= $sugarcube_endyear) OR tracks.year = '' AND tracks.secs >= $sugarcube_fs_length_low AND tracks.secs <= $sugarcube_fs_length_high order by random() limit 10";
    }
    elsif ( $sugarcube_filetype == 1 ) {    # mp3
        $sql =
"SELECT tracks.url FROM tracks WHERE tracks.year >= $sugarcube_startyear AND tracks.year <= $sugarcube_endyear OR tracks.year = '' AND tracks.secs >= $sugarcube_fs_length_low AND tracks.secs <= $sugarcube_fs_length_high AND tracks.content_type = 'mp3' order by random() limit 10";
    }
    elsif ( $sugarcube_filetype == 2 ) {    # flac
        $sql =
"SELECT tracks.url FROM tracks WHERE tracks.year >= $sugarcube_startyear AND tracks.year <= $sugarcube_endyear OR tracks.year = '' AND tracks.secs >= $sugarcube_fs_length_low AND tracks.secs <= $sugarcube_fs_length_high AND tracks.content_type = 'flac' order by random() limit 10";
    }

    my $sth = $dbh->prepare($sql);
    $sth->execute();

    my $array_ref = $sth->fetchall_arrayref();
    foreach my $row (@$array_ref) {
        push @myworkingset, my ($url) = @$row;
    }

    $sth->finish();
    return @myworkingset;
}

# Select Random Failback Tracks
# Select tracks either limited to mp3 or FLAC or allow anything
# Used in FreeStyle Mode
# 0 = Anything
# 1 = MP3
# 2 = FLAC
# Select Tracks ...Normal 0 tracks.secs >= 0 AND tracks.secs <= 18000
# Select Tracks ...Short 1 (5mins) tracks.secs >= 0 AND tracks.secs <= 300
# Select Tracks ...Long 2  (>5mins) tracks.secs >= 300 AND tracks.secs <= 18000
sub FSgetRealRandomSubset {
    no warnings 'numeric';

    my $client = shift;

    my @myworkingset = ();

    my $sugarcube_filetype = $prefs->client($client)->get('sugarcube_filetype');

    if ( $sugarcube_filetype eq "" ) {
        $sugarcube_filetype = 0;    # Default Anything
    }

    my $sugarcube_fs_length =
      $prefs->client($client)->get('sugarcube_fs_length');    # Length of Track

    my $sugarcube_fs_length_low;
    my $sugarcube_fs_length_high;

    # Select Tracks ...Normal 0 tracks.secs >= 0 AND tracks.secs <= 18000
    if ( $sugarcube_fs_length eq "" || $sugarcube_fs_length == 0 ) {
        $sugarcube_fs_length_low  = '0';
        $sugarcube_fs_length_high = '18000';

# Select Tracks ...Short 1 (Block Intro Tracks) tracks.secs >= 60 AND tracks.secs <= 300
    }
    elsif ( $sugarcube_fs_length == 1 ) {
        $sugarcube_fs_length_low  = '60';
        $sugarcube_fs_length_high = '18000';

      # Select Tracks ...Short 2 (5mins) tracks.secs >= 0 AND tracks.secs <= 300
    }
    elsif ( $sugarcube_fs_length == 2 ) {
        $sugarcube_fs_length_low  = '0';
        $sugarcube_fs_length_high = '300';

 # Select Tracks ...Long 3  (>5mins) tracks.secs >= 300 AND tracks.secs <= 18000
    }
    elsif ( $sugarcube_fs_length == 3 ) {
        $sugarcube_fs_length_low  = '300';
        $sugarcube_fs_length_high = '18000';
    }

    my $dbh           = Slim::Schema->storage->dbh();
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    $sugarcube_fs_length_low  = $dbh->quote($sugarcube_fs_length_low);
    $sugarcube_fs_length_high = $dbh->quote($sugarcube_fs_length_high);

    my $sql;

    if ( $sugarcube_filetype == 0 ) {   # Anything normal no file type filtering
        $sql =
"SELECT tracks.url FROM tracks WHERE tracks.secs >= $sugarcube_fs_length_low AND tracks.secs <= $sugarcube_fs_length_high order by random() limit 10";
    }
    elsif ( $sugarcube_filetype == 1 ) {    # mp3
        $sql =
"SELECT tracks.url FROM tracks WHERE tracks.content_type = 'mp3' AND tracks.secs >= $sugarcube_fs_length_low AND tracks.secs <= $sugarcube_fs_length_high order by random() limit 10";
    }
    elsif ( $sugarcube_filetype == 2 ) {    # flac
        $sql =
"SELECT tracks.url FROM tracks WHERE tracks.content_type = 'flac' AND tracks.secs >= $sugarcube_fs_length_low AND tracks.secs <= $sugarcube_fs_length_high order by random() limit 10";
    }

    my $sth = $dbh->prepare($sql);
    $sth->execute();

    my $array_ref = $sth->fetchall_arrayref();
    foreach my $row (@$array_ref) {
        push @myworkingset, my ($url) = @$row;
    }

    $sth->finish();
    return @myworkingset;
}

#TrackStat
sub getTSSongDetails {
    my $song = shift;
    my (
        $CurrentArtist, $CurrentTrack,    $CurrentAlbum,
        $CurrentGenre,  $CurrentAlbumArt, $FullAlbum,
        $PC,            $Rat,             $LP
    );

    my $dbh           = Slim::Schema->storage->dbh();
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    my $sth = $dbh->prepare(
'SELECT contributors.name, tracks.title, albums.title, genres.name, tracks.coverid, tracks.album, track_statistics.playCount, track_statistics.rating, track_statistics.lastPlayed FROM albums INNER JOIN contributors ON (albums.contributor = contributors.id) INNER JOIN tracks ON (tracks.album = albums.id)  INNER JOIN genres ON (genre_track.genre = genres.id) INNER JOIN genre_track ON (genre_track.track = tracks.id) INNER JOIN track_statistics ON (tracks.url = track_statistics.url) where tracks.url = ?'
    );

    $sth->execute($song);
    $sth->bind_col( 1, \$CurrentArtist );
    $sth->bind_col( 2, \$CurrentTrack );
    $sth->bind_col( 3, \$CurrentAlbum );
    $sth->bind_col( 4, \$CurrentGenre );
    $sth->bind_col( 5, \$CurrentAlbumArt );
    $sth->bind_col( 6, \$FullAlbum );
    $sth->bind_col( 7, \$PC );
    $sth->bind_col( 8, \$Rat );
    $sth->bind_col( 9, \$LP );

    if ( $sth->fetch() ) {

        if ( !defined($PC) || $PC eq '' ) {
            $PC = 'Never Played';
        }
        if ( !defined($Rat) || $Rat eq '' ) {
            $Rat = 'Not Rated';
        }

        if ( !defined($LP) || $LP == -1 ) {
            $LP = 'Never Played';
        }
        else {
            $LP = localtime($LP);
            my $testdate = index( $LP, "1970" );
            if ( $testdate != -1 ) { $LP = "Never Played"; }
        }

        $CurrentArtist =
          Slim::Utils::Unicode::utf8decode( $CurrentArtist, 'utf8' );
        $CurrentTrack =
          Slim::Utils::Unicode::utf8decode( $CurrentTrack, 'utf8' );
        $CurrentAlbum =
          Slim::Utils::Unicode::utf8decode( $CurrentAlbum, 'utf8' );
        $CurrentGenre =
          Slim::Utils::Unicode::utf8decode( $CurrentGenre, 'utf8' );
        $CurrentAlbumArt =
          Slim::Utils::Unicode::utf8decode( $CurrentAlbumArt, 'utf8' );
        $FullAlbum = Slim::Utils::Unicode::utf8decode( $FullAlbum, 'utf8' );
        $PC        = Slim::Utils::Unicode::utf8decode( $PC,        'utf8' );
        $Rat       = Slim::Utils::Unicode::utf8decode( $Rat,       'utf8' );
        $LP        = Slim::Utils::Unicode::utf8decode( $LP,        'utf8' );
    }

    $sth->finish();

    return (
        $CurrentArtist, $CurrentTrack,    $CurrentAlbum,
        $CurrentGenre,  $CurrentAlbumArt, $FullAlbum,
        $PC,            $Rat,             $LP
    );
}

sub getmyTSNextSong {
    no warnings 'numeric';

    my $client = shift;
    my $song;
    my (
        $CurrentArtist, $CurrentTrack,    $CurrentAlbum,
        $CurrentGenre,  $CurrentAlbumArt, $FullAlbum,
        $PC,            $Rat,             $LP
    );
    my $songIndex = Slim::Player::Source::streamingSongIndex($client);
    $songIndex++;
    my $listlength = Slim::Player::Playlist::count($client);
    if ( $songIndex == $listlength ) { $songIndex--; }
    my $url = Slim::Player::Playlist::song( $client, $songIndex );
    my $track = Slim::Schema->rs('Track')->objectForUrl(
        {
            'url' => $url,
        }
    );
    my $trackid = $track->id;

    my $dbh           = Slim::Schema->storage->dbh();
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    my $sth = $dbh->prepare(
'SELECT contributors.name, tracks.title, albums.title, genres.name, tracks.coverid, tracks.album, track_statistics.playCount, track_statistics.rating, track_statistics.lastPlayed FROM albums INNER JOIN contributors ON (albums.contributor = contributors.id) INNER JOIN tracks ON (tracks.album = albums.id)  INNER JOIN genres ON (genre_track.genre = genres.id) INNER JOIN genre_track ON (genre_track.track = tracks.id) INNER JOIN track_statistics ON (tracks.url = track_statistics.url) where tracks.id = ?'
    );

    $sth->execute($trackid);
    $sth->bind_col( 1, \$CurrentArtist );
    $sth->bind_col( 2, \$CurrentTrack );
    $sth->bind_col( 3, \$CurrentAlbum );
    $sth->bind_col( 4, \$CurrentGenre );
    $sth->bind_col( 5, \$CurrentAlbumArt );
    $sth->bind_col( 6, \$FullAlbum );
    $sth->bind_col( 7, \$PC );
    $sth->bind_col( 8, \$Rat );
    $sth->bind_col( 9, \$LP );

    if ( $sth->fetch() ) {

        if ( !defined($PC) || $PC eq '' ) {
            $PC = 'Never Played';
        }
        if ( !defined($Rat) || $Rat eq '' ) {
            $Rat = 'Not Rated';
        }

        if ( !defined($LP) || $LP == -1 ) {
            $LP = 'Never Played';
        }
        else {
            $LP = localtime($LP);
            my $testdate = index( $LP, "1970" );
            if ( $testdate != -1 ) { $LP = "Never Played"; }
        }

        $CurrentArtist =
          Slim::Utils::Unicode::utf8decode( $CurrentArtist, 'utf8' );
        $CurrentTrack =
          Slim::Utils::Unicode::utf8decode( $CurrentTrack, 'utf8' );
        $CurrentAlbum =
          Slim::Utils::Unicode::utf8decode( $CurrentAlbum, 'utf8' );
        $CurrentGenre =
          Slim::Utils::Unicode::utf8decode( $CurrentGenre, 'utf8' );
        $CurrentAlbumArt =
          Slim::Utils::Unicode::utf8decode( $CurrentAlbumArt, 'utf8' );
        $FullAlbum = Slim::Utils::Unicode::utf8decode( $FullAlbum, 'utf8' );
        $PC        = Slim::Utils::Unicode::utf8decode( $PC,        'utf8' );
        $Rat       = Slim::Utils::Unicode::utf8decode( $Rat,       'utf8' );
        $LP        = Slim::Utils::Unicode::utf8decode( $LP,        'utf8' );
    }

    $sth->finish();
    return (
        $CurrentArtist, $CurrentTrack,    $CurrentAlbum,
        $CurrentGenre,  $CurrentAlbumArt, $FullAlbum,
        $PC,            $Rat,             $LP
    );
}

sub getSongDetails {
    my $song = shift;
    my (
        $CurrentArtist, $CurrentTrack,    $CurrentAlbum,
        $CurrentGenre,  $CurrentAlbumArt, $FullAlbum
    );

    my $dbh           = Slim::Schema->storage->dbh();
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    my $sth = $dbh->prepare(
'SELECT contributors.name, tracks.title, albums.title, genres.name, tracks.coverid, tracks.album FROM albums INNER JOIN contributors ON (albums.contributor = contributors.id) INNER JOIN tracks ON (tracks.album = albums.id)  INNER JOIN genres ON (genre_track.genre = genres.id) INNER JOIN genre_track ON (genre_track.track = tracks.id) where tracks.url = ?'
    );
    $sth->execute($song);
    $sth->bind_col( 1, \$CurrentArtist );
    $sth->bind_col( 2, \$CurrentTrack );
    $sth->bind_col( 3, \$CurrentAlbum );
    $sth->bind_col( 4, \$CurrentGenre );
    $sth->bind_col( 5, \$CurrentAlbumArt );
    $sth->bind_col( 6, \$FullAlbum );

    if ( $sth->fetch() ) {
        $CurrentArtist =
          Slim::Utils::Unicode::utf8decode( $CurrentArtist, 'utf8' );
        $CurrentTrack =
          Slim::Utils::Unicode::utf8decode( $CurrentTrack, 'utf8' );
        $CurrentAlbum =
          Slim::Utils::Unicode::utf8decode( $CurrentAlbum, 'utf8' );
        $CurrentGenre =
          Slim::Utils::Unicode::utf8decode( $CurrentGenre, 'utf8' );
        $CurrentAlbumArt =
          Slim::Utils::Unicode::utf8decode( $CurrentAlbumArt, 'utf8' );
        $FullAlbum = Slim::Utils::Unicode::utf8decode( $FullAlbum, 'utf8' );
    }

    $sth->finish();
    return (
        $CurrentArtist, $CurrentTrack,    $CurrentAlbum,
        $CurrentGenre,  $CurrentAlbumArt, $FullAlbum
    );
}

sub getmyNextSong {
    no warnings 'numeric';

    my $client = shift;
    my $song;
    my (
        $CurrentArtist, $CurrentTrack,    $CurrentAlbum,
        $CurrentGenre,  $CurrentAlbumArt, $FullAlbum
    );
    my $songIndex = Slim::Player::Source::streamingSongIndex($client);
    $songIndex++;
    my $listlength = Slim::Player::Playlist::count($client);
    if ( $songIndex == $listlength ) { $songIndex--; }
    my $url = Slim::Player::Playlist::song( $client, $songIndex );
    my $track = Slim::Schema->rs('Track')->objectForUrl(
        {
            'url' => $url,
        }
    );
    my $trackid = $track->id;

    my $dbh           = Slim::Schema->storage->dbh();
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    my $sth = $dbh->prepare(
'SELECT contributors.name, tracks.title, albums.title, genres.name, tracks.coverid, tracks.album FROM albums INNER JOIN contributors ON (albums.contributor = contributors.id) INNER JOIN tracks ON (tracks.album = albums.id)  INNER JOIN genres ON (genre_track.genre = genres.id) INNER JOIN genre_track ON (genre_track.track = tracks.id) where tracks.id = ?'
    );
    $sth->execute($trackid);
    $sth->bind_col( 1, \$CurrentArtist );
    $sth->bind_col( 2, \$CurrentTrack );
    $sth->bind_col( 3, \$CurrentAlbum );
    $sth->bind_col( 4, \$CurrentGenre );
    $sth->bind_col( 5, \$CurrentAlbumArt );
    $sth->bind_col( 6, \$FullAlbum );

    if ( $sth->fetch() ) {
        $CurrentArtist =
          Slim::Utils::Unicode::utf8decode( $CurrentArtist, 'utf8' );
        $CurrentTrack =
          Slim::Utils::Unicode::utf8decode( $CurrentTrack, 'utf8' );
        $CurrentAlbum =
          Slim::Utils::Unicode::utf8decode( $CurrentAlbum, 'utf8' );
        $CurrentGenre =
          Slim::Utils::Unicode::utf8decode( $CurrentGenre, 'utf8' );
        $CurrentAlbumArt =
          Slim::Utils::Unicode::utf8decode( $CurrentAlbumArt, 'utf8' );
        $FullAlbum = Slim::Utils::Unicode::utf8decode( $FullAlbum, 'utf8' );
    }

    $sth->finish();

    return (
        $CurrentArtist, $CurrentTrack,    $CurrentAlbum,
        $CurrentGenre,  $CurrentAlbumArt, $FullAlbum
    );
}

sub getGenre {
    my $client = shift;
    my $song   = shift;
    my $SCGENRE;

    my $dbh           = Slim::Schema->storage->dbh();
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    my $sth = $dbh->prepare(
'SELECT genres.name FROM contributor_track INNER JOIN tracks ON (contributor_track.track = tracks.id) INNER JOIN contributors ON (contributor_track.contributor = contributors.id) INNER JOIN genre_track ON (genre_track.track = tracks.id) INNER JOIN genres ON (genre_track.genre = genres.id) WHERE tracks.url = ?'
    );
    $sth->execute($song);
    $sth->bind_col( 1, \$SCGENRE );
    if ( $sth->fetch() ) {
        $SCGENRE = Slim::Utils::Unicode::utf8decode( $SCGENRE, 'utf8' );
    }

    $sth->finish();

    return ($SCGENRE);
}

sub getSongTechnical {
    my $client = shift;
    my $song   = shift;
    my ( $SCTitle, $SCCover, $SCReplaygain, $SCAlbumgain );

    my $dbh           = Slim::Schema->storage->dbh();
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    my $sth = $dbh->prepare(
'SELECT tracks.title, tracks.cover, tracks.replay_gain, albums.replay_gain FROM albums INNER JOIN contributors ON (albums.contributor = contributors.id) INNER JOIN tracks ON (tracks.album = albums.id) where tracks.url = ?'
    );
    $sth->execute($song);
    $sth->bind_col( 1, \$SCTitle );
    $sth->bind_col( 2, \$SCCover );
    $sth->bind_col( 3, \$SCReplaygain );
    $sth->bind_col( 4, \$SCAlbumgain );

    if ( $sth->fetch() ) {
        $SCTitle = Slim::Utils::Unicode::utf8decode( $SCTitle, 'utf8' );
        $SCCover = Slim::Utils::Unicode::utf8decode( $SCCover, 'utf8' );
        $SCReplaygain =
          Slim::Utils::Unicode::utf8decode( $SCReplaygain, 'utf8' );
        $SCAlbumgain = Slim::Utils::Unicode::utf8decode( $SCAlbumgain, 'utf8' );
    }

    $sth->finish();

    return ( $SCTitle, $SCCover, $SCReplaygain, $SCAlbumgain );
}

sub wipeourtracks {
    my $client   = shift;
    my $clientid = Slim::Player::Client::id($client);

    my $path ||= Slim::Utils::OSDetect::dirsFor('prefs');
    $path = catfile( $path, 'plugin', 'sugarcube.db' );

    my $dbh = DBI->connect("dbi:SQLite:$path")
      || die "Cannot connect: $DBI::errstr";
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    $dbh->do("DELETE FROM WorkingSet WHERE client = '$clientid' ");
    $dbh->do("DELETE FROM AlbumTracker WHERE client = '$clientid' ");
    $dbh->do("DELETE FROM ArtistTracker WHERE client = '$clientid' ");
    $dbh->do("DELETE FROM TrackTracker WHERE client = '$clientid' ");
    $dbh->do("DELETE FROM History WHERE client = '$clientid' ");

    $dbh->disconnect;
    return;
}

sub playlistcull {
    no warnings 'numeric';

    my $client      = shift;
    my $songIndex   = Slim::Player::Source::streamingSongIndex($client);
    my $songsToKeep = $prefs->client($client)->get('sugarcube_clutter');
    if ( !defined $songsToKeep ) { $songsToKeep = 5; }
    if ( $songIndex && $songsToKeep ne '' && $songIndex > $songsToKeep ) {
        for ( my $i = 0 ; $i < $songIndex - $songsToKeep ; $i++ ) {
            my $request = $client->execute( [ 'playlist', 'delete', 0 ] );
        }
    }
}

sub CheckPosition {
    my $client          = shift;
    my $listlength      = Slim::Player::Playlist::count($client);
    my $playingTrackPos = Slim::Player::Source::playingSongIndex($client);
    my $returnvalue     = ( $listlength - $playingTrackPos );
    return $returnvalue;
}

sub init {
    $log->info("Initialising SugarCube Database\n");
    my $path ||= Slim::Utils::OSDetect::dirsFor('prefs');
    $path = catfile( $path, 'plugin', 'sugarcube.db' );

    my $dbh = DBI->connect("dbi:SQLite:$path")
      || die "Cannot connect: $DBI::errstr";
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    $dbh->do(
"CREATE TABLE IF NOT EXISTS sugarcubeclients (id INTEGER PRIMARY KEY, client, persona)"
    );
    $dbh->do(
"CREATE TABLE IF NOT EXISTS WorkingSet (id INTEGER PRIMARY KEY, client, trackingno, temptrack, SCtrack, SCalbum, SCgenres, SCartist, SCplaycount integer, SCrating integer, SClastplayed integer, cover, album)"
    );
    $dbh->do(
"CREATE TABLE IF NOT EXISTS AlbumTracker (id INTEGER PRIMARY KEY, client, SCalbum text unique)"
    );
    $dbh->do(
"CREATE TABLE IF NOT EXISTS ArtistTracker (id INTEGER PRIMARY KEY, client, SCartist text unique)"
    );
    $dbh->do(
"CREATE TABLE IF NOT EXISTS TrackTracker (id INTEGER PRIMARY KEY, client, track text unique)"
    );
    $dbh->do(
"CREATE TABLE IF NOT EXISTS History (id INTEGER PRIMARY KEY, client, artist,track,album,genre,albumart,fullalbum)"
    );

    my $catalog_rowset =
      $dbh->selectall_arrayref("PRAGMA table_info(WorkingSet)");
    my @col_names = map { $_->[1] } @{$catalog_rowset};
    if ( grep { $_ eq 'cover' } @col_names ) {

        #	$log->debug("Database tables are up to date\n");
    }
    else {
        $log->debug("Updating database table\n");
        $dbh->do("ALTER TABLE WorkingSet ADD cover");
        $dbh->do("ALTER TABLE WorkingSet ADD album");
        $dbh->do(
"CREATE TABLE IF NOT EXISTS previoustrack (id INTEGER PRIMARY KEY, client, temptrack, SCtrack, SCalbum, SCgenres, SCartist, SCplaycount integer, SCrating integer, SClastplayed integer, cover)"
        );
    }
    my $catalog_rowset =
      $dbh->selectall_arrayref("PRAGMA table_info(WorkingSet)");
    my @col_names = map { $_->[1] } @{$catalog_rowset};
    if ( grep { $_ eq 'trackid' } @col_names ) {
        $log->debug("Database tables are ready\n");
    }
    else {
        $log->debug("Updating database table some more\n");
        $dbh->do("ALTER TABLE WorkingSet ADD trackid");
    }
    _bridgeTable($dbh);
    $dbh->do("DROP TABLE IF EXISTS sugarcubeversion");
    $dbh->do("DROP TABLE IF EXISTS MIPReturned");
    $dbh->disconnect;
}

sub myworkingset {
    no warnings 'numeric';

    my $client = shift;
    my (@miparray) = @_;

    my $clientid = Slim::Player::Client::id($client);
    my $path ||= Slim::Utils::OSDetect::dirsFor('prefs');

    $path = catfile( $path, 'plugin', 'sugarcube.db' );
    my $dbh = DBI->connect("dbi:SQLite:$path")
      || die "Cannot connect: $DBI::errstr";
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    my $sth =
      $dbh->prepare("DELETE FROM WorkingSet WHERE client = '$clientid' ");
    $sth->execute();

    my $sql =
qq{INSERT INTO WorkingSet (client, trackingno, temptrack, SCtrack, SCalbum, SCgenres, SCartist, SCplaycount, SCrating, SClastplayed, cover, album, trackid) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)};
    my $sth = $dbh->prepare($sql);

    my $arraysize = scalar(@miparray);
    my $i         = 0;
    while ( $i < $arraysize ) {
        my $SCplaycount  = $miparray[ $i + 5 ];
        my $SCrating     = $miparray[ $i + 6 ];
        my $SClastplayed = $miparray[ $i + 7 ];

        # If these are not set ie. trackstat not installed set to -1

        $SCplaycount += 0;
        if ( $SCplaycount <= 0 ) {
            $SCplaycount = -1;
        }
        $SCrating += 0;
        if ( $SCrating <= 0 ) {
            $SCrating = -1;
        }
        $SClastplayed += 0;
        if ( $SClastplayed <= 0 ) {
            $SClastplayed = -1;
        }

        $sth->bind_param( 1, $clientid,     SQL_VARCHAR );
        $sth->bind_param( 2, 'OK',          SQL_VARCHAR );
        $sth->bind_param( 3, $miparray[$i], SQL_VARCHAR )
          ;    # temptrack; track filename
        $sth->bind_param( 4,  $miparray[ $i + 1 ],  SQL_VARCHAR ); #SCTrack
        $sth->bind_param( 5,  $miparray[ $i + 2 ],  SQL_VARCHAR ); #SCAlbum
        $sth->bind_param( 6,  $miparray[ $i + 3 ],  SQL_VARCHAR ); #SCgenres
        $sth->bind_param( 7,  $miparray[ $i + 4 ],  SQL_VARCHAR ); # SCartist
        $sth->bind_param( 8,  $SCplaycount,         SQL_INTEGER ); # playcount
        $sth->bind_param( 9,  $SCrating,            SQL_INTEGER ); # rating
        $sth->bind_param( 10, $SClastplayed,        SQL_INTEGER ); # last played
        $sth->bind_param( 11, $miparray[ $i + 8 ],  SQL_VARCHAR ); # cover
        $sth->bind_param( 12, $miparray[ $i + 9 ],  SQL_VARCHAR ); # album
        $sth->bind_param( 13, $miparray[ $i + 10 ], SQL_VARCHAR ); # trackid
        $sth->execute;
        $i = $i + 11;    # INCREMENT IF ADDING COLUMNS
    }

    $sth->finish();
    return;
}

sub AlbumArtistTracker {
    no warnings 'numeric';

    my $client   = shift;
    my $album    = shift;
    my $artist   = shift;
    my $clientid = Slim::Player::Client::id($client);

    my $sugarcube_blockalbum =
      $prefs->client($client)->get('sugarcube_blockalbum');
    if ( $sugarcube_blockalbum eq '' ) {
        $log->debug(
            "Not defined; setting Default Album blocking to 5 tracks\n");
        $sugarcube_blockalbum = 5;
        $prefs->client($client)
          ->set( 'sugarcube_blockalbum', "$sugarcube_blockalbum" );
    }

    my $sugarcube_blockartist =
      $prefs->client($client)->get('sugarcube_blockartist');
    if ( $sugarcube_blockartist eq '' ) {
        $log->debug(
            "Not defined; setting Default Artist blocking to 5 tracks\n");
        $sugarcube_blockartist = 5;
        $prefs->client($client)
          ->set( 'sugarcube_blockartist', "$sugarcube_blockartist" );
    }

    my $path ||= Slim::Utils::OSDetect::dirsFor('prefs');
    $path = catfile( $path, 'plugin', 'sugarcube.db' );

    my $dbh = DBI->connect("dbi:SQLite:$path")
      || die "Cannot connect: $DBI::errstr";
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    if (
           $album ne "No Album"
        && $album ne "Žádné album"
        && $album ne "Intet album"
        && $album ne "Kein Album"
        && $album ne "Sin álbum"
        && $album ne "Ei levyä"
        && $album ne "Pas d'album"
        && $album ne "Nessun album"
        && $album ne "Geen album"
        && $album ne "Ingen album"
        && $album ne "Brak albumu"
        && $album ne "Sem Álbum"
        && $album ne "Inget album"

      )

    {  # LMS sketchy idea if the track has no album, so dont save it into the db

        my $sql =
qq{INSERT OR REPLACE INTO AlbumTracker (client, SCalbum) VALUES (?,?)};
        my $sth = $dbh->prepare($sql);
        $sth->bind_param( 1, $clientid, SQL_VARCHAR );
        $sth->bind_param( 2, $album,    SQL_VARCHAR );
        $sth->execute;
        $sth->finish();

        eval {
            $dbh->do(
"DELETE FROM AlbumTracker WHERE client = ? AND id NOT IN (SELECT id FROM AlbumTracker WHERE client = ? ORDER BY id DESC LIMIT ?)",
                undef, $clientid, $clientid, int($sugarcube_blockalbum)
            );
        };
    }
    else {
        #$log->debug("########### HAVE A NO ALBUM; $album\n");
    }

    # Various Artists Block
    if ( lc($artist) eq 'various artists' ) {
        my $sugarcube_vartist =
          $prefs->client($client)->get('sugarcube_vartist');
        if ( $sugarcube_vartist == 1 ) {
            return;
        }
    }

    my $sql =
      qq{INSERT OR REPLACE INTO ArtistTracker (client, SCartist) VALUES (?,?)};
    my $sth = $dbh->prepare($sql);
    $sth->bind_param( 1, $clientid, SQL_VARCHAR );
    $sth->bind_param( 2, $artist,   SQL_VARCHAR );
    $sth->execute;
    $sth->finish();

    eval {
        $dbh->do(
"DELETE FROM ArtistTracker WHERE client = ? AND id NOT IN (SELECT id FROM ArtistTracker WHERE client = ? ORDER BY id DESC LIMIT ?)",
            undef, $clientid, $clientid, int($sugarcube_blockartist)
        );
    };
    $sth->finish();
    return;
}

sub TrackTracker {
    my $client = shift;
    my $track  = shift;

    my $clientid = Slim::Player::Client::id($client);

    my $sugarcube_remembertracks =
      $prefs->client($client)->get('sugarcube_remembertracks');
    if ( $sugarcube_remembertracks eq '' ) {
        $log->debug("Not defined; setting Default Track block to 5 tracks\n");
        $sugarcube_remembertracks = 5;
        $prefs->client($client)
          ->set( 'sugarcube_remembertracks', "$sugarcube_remembertracks" );
    }

    $log->debug("\nInsert into Database Playing Track:\n$track\n");

    my $path ||= Slim::Utils::OSDetect::dirsFor('prefs');
    $path = catfile( $path, 'plugin', 'sugarcube.db' );

    my $dbh = DBI->connect("dbi:SQLite:$path")
      or die "SugarCube Database Not Ready.. Please Wait 5 secs and retry\n";
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    my $sql =
      qq{INSERT OR REPLACE INTO TrackTracker (client, track) VALUES (?,?)};
    my $sth = $dbh->prepare($sql);
    $sth->bind_param( 1, $clientid, SQL_VARCHAR );
    $sth->bind_param( 2, $track,    SQL_VARCHAR );
    $sth->execute;
    $sth->finish();

    eval {
        $dbh->do(
"DELETE FROM TrackTracker WHERE client = ? AND id NOT IN (SELECT id FROM TrackTracker WHERE client = ? ORDER BY id DESC LIMIT ?)",
            undef, $clientid, $clientid, int($sugarcube_remembertracks)
        );
    };
    $sth->finish();
    return;
}

sub mystuff {
    my $client       = shift;
    my @myworkingset = ();
    my $clientid     = Slim::Player::Client::id($client);

    my $path ||= Slim::Utils::OSDetect::dirsFor('prefs');
    $path = catfile( $path, 'plugin', 'sugarcube.db' );
    my $dbh = DBI->connect("dbi:SQLite:$path")
      || die "Cannot connect: $DBI::errstr";
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    my $sth = $dbh->prepare(
"SELECT temptrack, SCTrack, SCalbum, SCgenres, SCartist, SCplaycount, SCrating, SClastplayed, cover, album FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY id ASC"
    );
    $sth->execute();

    my $array_ref = $sth->fetchall_arrayref();
    foreach my $row (@$array_ref) {
        push @myworkingset,
          my (
            $url,       $track,  $SCalbum,    $genres, $artist,
            $playcount, $rating, $lastplayed, $cover,  $album
          ) = @$row;
    }
    $sth->finish();
    return @myworkingset;
}

# get tracks for dupper
sub dup_tracks {
    my $client       = shift;
    my @myworkingset = ();
    my $clientid     = Slim::Player::Client::id($client);

    my $path ||= Slim::Utils::OSDetect::dirsFor('prefs');
    $path = catfile( $path, 'plugin', 'sugarcube.db' );
    my $dbh = DBI->connect("dbi:SQLite:$path")
      || die "Cannot connect: $DBI::errstr";
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    my $sth = $dbh->prepare(
"SELECT temptrack, SCTrack, SCalbum, SCgenres, SCartist FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid'"
    );
    $sth->execute();

    my $array_ref = $sth->fetchall_arrayref();
    foreach my $row (@$array_ref) {
        push @myworkingset,
          my ( $url, $track, $SCalbum, $genres, $artist ) = @$row;
    }

    $sth->finish();
    return @myworkingset;
}

sub tssorting {
    no warnings 'numeric';

    my $client                    = shift;
    my $sugarcube_ts_recentplayed = shift;
    my $sugarcube_ts_playcount    = shift;
    my $sugarcube_ts_rating       = shift;
    my $sth;
    my $metadata =
'temptrack, SCTrack, SCalbum, SCgenres, SCartist, SCplaycount, SCrating, SClastplayed, cover, album';
    my @myworkingset = ();
    my $clientid     = Slim::Player::Client::id($client);

    my $path ||= Slim::Utils::OSDetect::dirsFor('prefs');
    $path = catfile( $path, 'plugin', 'sugarcube.db' );
    my $dbh = DBI->connect("dbi:SQLite:$path")
      || die "Cannot connect: $DBI::errstr";
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    $log->debug("TrackStat - Sorting Requested\n");

    if ( $sugarcube_ts_playcount == 1 ) {

        #	$log->debug("TrackStat - Lowest Playcount\n");
    }
    elsif ( $sugarcube_ts_playcount == 2 ) {

        #	$log->debug("TrackStat - Highest Playcount\n");
    }
    if ( $sugarcube_ts_rating == 1 ) {

        #	$log->debug("TrackStat - Lowest Rating\n");
    }
    elsif ( $sugarcube_ts_rating == 2 ) {

        #	$log->debug("TrackStat - Highest Rating\n");
    }
    if ( $sugarcube_ts_recentplayed == 1 ) {

        #	$log->debug("TrackStat - Recently Played\n");
    }
    elsif ( $sugarcube_ts_recentplayed == 2 ) {

        #	$log->debug("TrackStat - Not Recently Played\n");
    }

#$log->debug("TrackStat WITH Sorting; PC;$sugarcube_ts_playcount, R;$sugarcube_ts_rating, RP;$sugarcube_ts_recentplayed\n");

#Track Playcount Setting - sugarcube_ts_playcount 	0=Dis 1=Lowest Playcount 	2=Highest Playcount
#Track Rating Setting - sugarcube_ts_rating 		0=Dis 1=Lowest Rating 		2=Highest Rating
#Track Played Setting - sugarcube_ts_recentplayed 	0=Dis 1=Recently Played 	2=Not Recently Played

    if (   ( $sugarcube_ts_playcount == 0 )
        && ( $sugarcube_ts_rating == 0 )
        && ( $sugarcube_ts_recentplayed == 1 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SClastplayed DESC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 0 )
        && ( $sugarcube_ts_rating == 0 )
        && ( $sugarcube_ts_recentplayed == 2 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SClastplayed ASC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 0 )
        && ( $sugarcube_ts_rating == 1 )
        && ( $sugarcube_ts_recentplayed == 0 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCrating ASC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 0 )
        && ( $sugarcube_ts_rating == 1 )
        && ( $sugarcube_ts_recentplayed == 1 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCrating ASC, WorkingSet.SClastplayed DESC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 0 )
        && ( $sugarcube_ts_rating == 1 )
        && ( $sugarcube_ts_recentplayed == 2 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCrating ASC, WorkingSet.SClastplayed ASC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 0 )
        && ( $sugarcube_ts_rating == 2 )
        && ( $sugarcube_ts_recentplayed == 0 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCrating DESC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 0 )
        && ( $sugarcube_ts_rating == 2 )
        && ( $sugarcube_ts_recentplayed == 1 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCrating DESC, WorkingSet.SClastplayed DESC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 0 )
        && ( $sugarcube_ts_rating == 2 )
        && ( $sugarcube_ts_recentplayed == 2 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCrating DESC, WorkingSet.SClastplayed ASC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 1 )
        && ( $sugarcube_ts_rating == 0 )
        && ( $sugarcube_ts_recentplayed == 0 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCplaycount ASC"
        );

        #	$log->debug("--ASC\n");
    }
    if (   ( $sugarcube_ts_playcount == 1 )
        && ( $sugarcube_ts_rating == 0 )
        && ( $sugarcube_ts_recentplayed == 1 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCplaycount ASC, WorkingSet.SClastplayed DESC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 1 )
        && ( $sugarcube_ts_rating == 0 )
        && ( $sugarcube_ts_recentplayed == 2 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCplaycount ASC, WorkingSet.SClastplayed ASC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 1 )
        && ( $sugarcube_ts_rating == 1 )
        && ( $sugarcube_ts_recentplayed == 0 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCplaycount ASC, WorkingSet.SCrating ASC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 1 )
        && ( $sugarcube_ts_rating == 2 )
        && ( $sugarcube_ts_recentplayed == 0 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCplaycount ASC, WorkingSet.SCrating DESC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 1 )
        && ( $sugarcube_ts_rating == 2 )
        && ( $sugarcube_ts_recentplayed == 1 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCplaycount ASC, WorkingSet.SCrating DESC, WorkingSet.SClastplayed DESC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 1 )
        && ( $sugarcube_ts_rating == 2 )
        && ( $sugarcube_ts_recentplayed == 2 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCplaycount ASC, WorkingSet.SCrating DESC, WorkingSet.SClastplayed ASC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 1 )
        && ( $sugarcube_ts_rating == 1 )
        && ( $sugarcube_ts_recentplayed == 1 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCplaycount ASC, WorkingSet.SCrating ASC, WorkingSet.SClastplayed DESC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 1 )
        && ( $sugarcube_ts_rating == 1 )
        && ( $sugarcube_ts_recentplayed == 2 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCplaycount ASC, WorkingSet.SCrating ASC, WorkingSet.SClastplayed ASC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 2 )
        && ( $sugarcube_ts_rating == 0 )
        && ( $sugarcube_ts_recentplayed == 0 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCplaycount DESC"
        );
        $log->debug("--DESC\n");
    }
    if (   ( $sugarcube_ts_playcount == 2 )
        && ( $sugarcube_ts_rating == 0 )
        && ( $sugarcube_ts_recentplayed == 1 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCplaycount DESC, WorkingSet.SClastplayed DESC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 2 )
        && ( $sugarcube_ts_rating == 0 )
        && ( $sugarcube_ts_recentplayed == 2 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCplaycount DESC, WorkingSet.SClastplayed ASC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 2 )
        && ( $sugarcube_ts_rating == 2 )
        && ( $sugarcube_ts_recentplayed == 1 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCplaycount DESC, WorkingSet.SCrating DESC, WorkingSet.SClastplayed DESC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 2 )
        && ( $sugarcube_ts_rating == 2 )
        && ( $sugarcube_ts_recentplayed == 2 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCplaycount DESC, WorkingSet.SCrating DESC, WorkingSet.SClastplayed ASC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 2 )
        && ( $sugarcube_ts_rating == 1 )
        && ( $sugarcube_ts_recentplayed == 0 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCplaycount DESC, WorkingSet.SCrating ASC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 2 )
        && ( $sugarcube_ts_rating == 2 )
        && ( $sugarcube_ts_recentplayed == 0 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCplaycount DESC, WorkingSet.SCrating DESC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 2 )
        && ( $sugarcube_ts_rating == 1 )
        && ( $sugarcube_ts_recentplayed == 1 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCplaycount DESC, WorkingSet.SCrating ASC, WorkingSet.SClastplayed DESC"
        );
    }
    if (   ( $sugarcube_ts_playcount == 2 )
        && ( $sugarcube_ts_rating == 1 )
        && ( $sugarcube_ts_recentplayed == 2 ) )
    {
        $sth = $dbh->prepare(
"SELECT $metadata FROM WorkingSet WHERE WorkingSet.trackingno = 'OK' AND client ='$clientid' ORDER BY WorkingSet.SCplaycount DESC, WorkingSet.SCrating ASC, WorkingSet.SClastplayed ASC"
        );
    }

    $sth->execute();
    my (
        $temptrack,   $SCTrack,  $SCalbum,      $SCgenres, $SCartist,
        $SCplaycount, $SCrating, $SClastplayed, $cover,    $album
    );

    $sth->bind_col( 1,  \$temptrack );
    $sth->bind_col( 2,  \$SCTrack );
    $sth->bind_col( 3,  \$SCalbum );
    $sth->bind_col( 4,  \$SCgenres );
    $sth->bind_col( 5,  \$SCartist );
    $sth->bind_col( 6,  \$SCplaycount );
    $sth->bind_col( 7,  \$SCrating );
    $sth->bind_col( 8,  \$SClastplayed );
    $sth->bind_col( 9,  \$cover );
    $sth->bind_col( 10, \$album );

    while ( $sth->fetch ) {
        push @myworkingset, $temptrack, $SCTrack, $SCalbum, $SCgenres,
          $SCartist, $SCplaycount, $SCrating, $SClastplayed, $cover, $album;

#$log->debug("PC;$SCplaycount R;$SCrating LP;$SClastplayed; $SCTrack,$SCalbum,$SCartist\n");
    }
    $sth->finish();
    return @myworkingset;
}

sub droptsmetrics {
    my $client   = shift;
    my $clientid = Slim::Player::Client::id($client);

    my $sugarcube_ts_trackrated =
      $prefs->client($client)->get('sugarcube_ts_trackrated');
    my $sugarcube_ts_pc_higher =
      $prefs->client($client)->get('sugarcube_ts_pc_higher');
    my $sugarcube_ts_lastplayed =
      $prefs->client($client)->get('sugarcube_ts_lastplayed');

    my $path ||= Slim::Utils::OSDetect::dirsFor('prefs');
    $path = catfile( $path, 'plugin', 'sugarcube.db' );
    my $dbh = DBI->connect("dbi:SQLite:$path")
      || die "Cannot connect: $DBI::errstr";
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    if ( $sugarcube_ts_trackrated eq '' ) {
        $prefs->client($client)->set( 'sugarcube_ts_trackrated', 0 );
        $sugarcube_ts_trackrated = 0;
    }
    if ( $sugarcube_ts_pc_higher eq '' ) {
        $prefs->client($client)->set( 'sugarcube_ts_pc_higher', 0 );
        $sugarcube_ts_pc_higher = 0;
    }
    if ( $sugarcube_ts_lastplayed eq '' ) {
        $prefs->client($client)->set( 'sugarcube_ts_lastplayed', 0 );
        $sugarcube_ts_lastplayed = 0;
    }

#	$log->debug("Track Rating: $sugarcube_ts_trackrated PlayCount: $sugarcube_ts_pc_higher LastPlayed: $sugarcube_ts_lastplayed\n");

    if ( $sugarcube_ts_trackrated == 0 ) {
        $log->debug("TrackStat - Use Track Rating - Disabled\n");
    }
    else {

        ## trackstat.plugin.pm line 1940
        my $ts_prefs = preferences('plugin.TrackStat');

        #rating_10scale == 0 if 1to5
        #rating_10scale == 1 if 1to10

        my $rating_scale = $ts_prefs->get('rating_10scale');

        if ( $rating_scale == 1 ) {    # TS scale is 1 to 10

            #	$log->debug("TrackStat - Is using Rating Scale of 1 to 10\n");
            if ( $sugarcube_ts_trackrated == 1 ) {
                $sugarcube_ts_trackrated = 14;
            }                          # TS1
            elsif ( $sugarcube_ts_trackrated == 2 ) {
                $sugarcube_ts_trackrated = 24;
            }                          # TS2
            elsif ( $sugarcube_ts_trackrated == 3 ) {
                $sugarcube_ts_trackrated = 34;
            }                          # TS3
            elsif ( $sugarcube_ts_trackrated == 4 ) {
                $sugarcube_ts_trackrated = 44;
            }                          # TS4
            elsif ( $sugarcube_ts_trackrated == 5 ) {
                $sugarcube_ts_trackrated = 54;
            }                          # TS5
            elsif ( $sugarcube_ts_trackrated == 6 ) {
                $sugarcube_ts_trackrated = 64;
            }                          # TS6
            elsif ( $sugarcube_ts_trackrated == 7 ) {
                $sugarcube_ts_trackrated = 74;
            }                          # TS7
            elsif ( $sugarcube_ts_trackrated == 8 ) {
                $sugarcube_ts_trackrated = 84;
            }                          # TS8
            elsif ( $sugarcube_ts_trackrated == 9 ) {
                $sugarcube_ts_trackrated = 94;
            }                          # TS9
            else { $sugarcube_ts_trackrated = 0; }

        }
        else {                         # TS rating 1 to 5

            #	$log->debug("TrackStat - Is using Rating Scale of 1 to 5\n");
            # TS0 is under 9
            if ( $sugarcube_ts_trackrated == 1 ) {
                $sugarcube_ts_trackrated = 29;
            }    # TS1 10 and 29
            elsif ( $sugarcube_ts_trackrated == 2 ) {
                $sugarcube_ts_trackrated = 49;
            }    # TS2 30 to 49
            elsif ( $sugarcube_ts_trackrated == 3 ) {
                $sugarcube_ts_trackrated = 69;
            }    # TS3 50 to 69
            elsif ( $sugarcube_ts_trackrated == 4 ) {
                $sugarcube_ts_trackrated = 89;
            }    # TS4 70 to 89
            else {
                $sugarcube_ts_trackrated = 0;
                $log->debug(
"***ERROR*** you set block higher than TrackStat Rating Scale.. (Change to Block 0 to 4) Ignoring Setting and using 0\n"
                );
            }
        }

#		$sugarcube_ts_trackrated *= 10;	# Bump it same as Trackstat
#		$sugarcube_ts_trackrated += 9;	# Trackstat tracks ratings of 1* or 2* may actually be 12 or 23 so we bump up to the 9 to catch these

    #		$log->debug("TrackStat - Drop between 0 and $sugarcube_ts_trackrated\n");

        my $sth = $dbh->prepare(
"SELECT DISTINCT WorkingSet.id FROM WorkingSet WHERE (WorkingSet.SCrating BETWEEN 0 AND '$sugarcube_ts_trackrated') AND WorkingSet.client ='$clientid'"
        );
        $sth->execute() or warn $dbh->errstr . "\n";
        my $array_ref = $sth->fetchall_arrayref();
        foreach my $row (@$array_ref) {

            my $sth = $dbh->prepare(
"UPDATE WorkingSet SET trackingno='DROPTSRATING' WHERE WorkingSet.id ='@$row'"
            );
            $sth->execute();
        }
        $sth->finish();
    }

    if ( $sugarcube_ts_pc_higher == 0 ) {

       #	$log->debug("TrackStat - Drop Tracks with Playcount N/A - DISABLED\n");
    }
    else {
#		$log->debug("TrackStat - Drop Tracks with Playcount >= $sugarcube_ts_pc_higher\n");
        my $sth = $dbh->prepare(
"SELECT DISTINCT WorkingSet.id FROM WorkingSet WHERE (WorkingSet.SCplaycount >= '$sugarcube_ts_pc_higher') AND WorkingSet.client ='$clientid'"
        );
        $sth->execute() or warn $dbh->errstr . "\n";
        my $array_ref = $sth->fetchall_arrayref();
        foreach my $row (@$array_ref) {
            my $sth = $dbh->prepare(
"UPDATE WorkingSet SET trackingno='DROPTSPLAYCOUNT' WHERE WorkingSet.id ='@$row'"
            );
            $sth->execute();

            #	$log->debug("Dropping track; '@$row'\n");
        }
        $sth->finish();
    }
    if ( $sugarcube_ts_lastplayed == 0 ) {

        #	$log->debug("TrackStat - Drop tracks Lastplayed N/A - DISABLED\n");
    }
    else {

        my $currenttime     = time;    # Current time in epoch
        my $epochYestertime = time -
          ( ( $sugarcube_ts_lastplayed * 24 ) * 60 * 60 )
          ;    # subtract secs in day from current epoch time

 #		$log->debug("TrackStat - Drop BETWEEN $epochYestertime AND $currenttime\n");

        my $sth = $dbh->prepare(
"SELECT DISTINCT WorkingSet.id FROM WorkingSet WHERE (WorkingSet.SClastplayed BETWEEN '$epochYestertime' AND '$currenttime') AND WorkingSet.client ='$clientid'"
        );
        $sth->execute() or warn $dbh->errstr . "\n";
        my $array_ref = $sth->fetchall_arrayref();
        foreach my $row (@$array_ref) {
            my $sth = $dbh->prepare(
"UPDATE WorkingSet SET trackingno='DROPTSLASTPLAYED' WHERE WorkingSet.id ='@$row'"
            );
            $sth->execute();
        }
        $sth->finish();
    }
}

# Drop blocked genres and (outside December) Christmas
# Genres are stored as "Pop;Slow" (all genres of the track); each one is checked.
# Only rows still 'OK' are touched, so the first (hardest) reason wins.
sub DropGenreAndXMas {
    no warnings 'numeric';
    my $client    = shift;
    my $sugarxmas = $prefs->get('sugarxmas');

    my %block = map { lc($_) => 1 }
      grep { defined $_ && $_ ne '' && $_ ne '0' && $_ ne '(None)' }
      map  { $prefs->client($client)->get($_) }
      qw(scblockgenre_always scblockgenre_alwaystwo scblockgenre_alwaysthree);

    if ( $sugarxmas == 1 && ( localtime() )[4] != 11 ) {    # not December
        $block{'xmas'}      = 1;
        $block{'christmas'} = 1;
    }
    return unless %block;

    my $dbh      = _scdb();
    my $clientid = Slim::Player::Client::id($client);
    my $rows     = $dbh->selectall_arrayref(
"SELECT id, SCgenres FROM WorkingSet WHERE client = ? AND trackingno = 'OK'",
        undef, $clientid
    ) || [];
    my $upd = $dbh->prepare(
        "UPDATE WorkingSet SET trackingno = 'DROPBLOCKEDGENRE' WHERE id = ?");
    foreach my $row (@$rows) {
        my @g = split( /\s*;\s*/, defined $row->[1] ? $row->[1] : '' );
        if ( grep { $block{ lc($_) } } @g ) {
            $upd->execute( $row->[0] );
        }
    }
    $upd->finish();
    $dbh->disconnect;
}

#Drop Artists (always-blocked first, then recently played artists)
sub DropArtists {
    my $client = shift;

    my $dbh = _scdb();
    my $clientid = $dbh->quote( Slim::Player::Client::id($client) );

    my @blocked = map { $dbh->quote( $prefs->client($client)->get($_) ) }
      qw(scblockartist_always scblockartist_alwaystwo scblockartist_alwaysthree);

    $dbh->do(
"UPDATE WorkingSet SET trackingno = 'DROPBLOCKEDARTIST' WHERE WorkingSet.client = $clientid AND WorkingSet.trackingno = 'OK' AND WorkingSet.SCartist IN ("
          . join( ',', @blocked ) . ")"
    ) || die "Could not execute: " . $dbh->errstr;

    $dbh->do(
"UPDATE WorkingSet SET trackingno = 'DROPARTIST' WHERE WorkingSet.client = $clientid AND WorkingSet.trackingno = 'OK' AND EXISTS (SELECT ArtistTracker.id FROM ArtistTracker WHERE ArtistTracker.SCartist = WorkingSet.SCartist AND ArtistTracker.client = WorkingSet.client)"
    ) || die "Could not execute: " . $dbh->errstr;
    $dbh->disconnect;
}

#Drop Albums (recently played albums)
sub DropAlbums {
    my $client = shift;
    my $dbh = _scdb();
    my $clientid = $dbh->quote( Slim::Player::Client::id($client) );
    $dbh->do(
"UPDATE WorkingSet SET trackingno = 'DROPALBUMS' WHERE WorkingSet.client = $clientid AND WorkingSet.trackingno = 'OK' AND EXISTS (SELECT AlbumTracker.id FROM AlbumTracker WHERE AlbumTracker.SCalbum = WorkingSet.SCalbum AND AlbumTracker.client = WorkingSet.client)"
    ) || die "Could not execute: " . $dbh->errstr;
    $dbh->disconnect;
}

# Drop tracks remembered in TrackTracker (played recently by this player)
sub DropEmPunk {
    my $client   = shift;
    my $clientid = Slim::Player::Client::id($client);
    my $dbh      = _scdb();
    $dbh->do(
"UPDATE WorkingSet SET trackingno = 'DROPPLAYEDALREADY' WHERE WorkingSet.client = ? AND WorkingSet.trackingno = 'OK' AND EXISTS (SELECT 1 FROM TrackTracker WHERE TrackTracker.client = WorkingSet.client AND WorkingSet.temptrack LIKE TrackTracker.track)",
        undef, $clientid
    );
    $dbh->disconnect;
}

sub update_duplicate {
    my $client    = shift;
    my $track_url = shift;

    my $sth;

    my $path ||= Slim::Utils::OSDetect::dirsFor('prefs');
    $path = catfile( $path, 'plugin', 'sugarcube.db' );
    my $dbh = DBI->connect("dbi:SQLite:$path")
      || die "Cannot connect: $DBI::errstr";
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    my $clientid = $dbh->quote( Slim::Player::Client::id($client) );
    my $track    = $dbh->quote($track_url);

    $sth = $dbh->prepare(
"UPDATE WorkingSet SET trackingno = 'DROPDUP' WHERE WorkingSet.temptrack = $track AND WorkingSet.client = $clientid"
    );
    $sth->execute() || die "Could not execute: " . $dbh->errstr;
}

sub StatsPuller {
    my $client   = shift;
    my $clientid = Slim::Player::Client::id($client);
    my (
        $line, $col1, $col2, $col3,  $col4,  $col5, $col6,
        $col7, $col8, $col9, $col10, $col11, $col12
    );
    my $sugarlvTS       = useTrackStat();
    my $sugarlviconsize = $prefs->get('sugarlviconsize');

    my $path ||= Slim::Utils::OSDetect::dirsFor('prefs');
    $path = catfile( $path, 'plugin', 'sugarcube.db' );

    my $dbh = DBI->connect("dbi:SQLite:$path")
      || die "Cannot connect: $DBI::errstr";
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    my $sth = $dbh->prepare(
"SELECT trackingno, SCtrack, SCalbum, SCartist, SCgenres, SCplaycount, SCrating, SClastplayed, temptrack, cover, album, trackid FROM WorkingSet WHERE WorkingSet.client = '$clientid' ORDER BY WorkingSet.trackingno DESC"
    );
    $sth->execute();
    $sth->bind_col( 1, \$col1 )
      ;    # tracking status ie. played already, playcount etc
    $sth->bind_col( 2,  \$col2 );     # track name
    $sth->bind_col( 3,  \$col3 );     # album name
    $sth->bind_col( 4,  \$col4 );     # artist name
    $sth->bind_col( 5,  \$col5 );     # genres
    $sth->bind_col( 6,  \$col6 );     # TS playcount
    $sth->bind_col( 7,  \$col7 );     # TS rating
    $sth->bind_col( 8,  \$col8 );     # TS lastplayed
    $sth->bind_col( 9,  \$col9 );     # temptrack file url
    $sth->bind_col( 10, \$col10 );    # albumart cover number
    $sth->bind_col( 11, \$col11 );    # full album id
    $sth->bind_col( 12, \$col12 );    # track id

    my $clientid = $client->id;
    $clientid =~ s/:/%3A/g;           # URI player id

    if ( $sugarlvTS == 1 ) {

        # TrackStat Enabled
        while ( $sth->fetch ) {
            my ( $col2, $col3, $col4, $col5 ) = _dec( $col2, $col3, $col4, $col5 );
            if ( $col6 == -1 ) { $col6 = 'Never Played'; }
            if ( $col7 == -1 ) { $col7 = 'Not Rated'; }
            if ( $col1 eq 'DROPBLOCKEDARTIST' ) {
                $col1 = 'Always Block Artist';
            }
            elsif ( $col1 eq 'DROPARTIST' )       { $col1 = 'Recent Artist'; }
            elsif ( $col1 eq 'DROPALBUMS' )       { $col1 = 'Recent Album'; }
            elsif ( $col1 eq 'DROPTSLASTPLAYED' ) { $col1 = 'Recently Played'; }
            elsif ( $col1 eq 'DROPPLAYEDALREADY' ) { $col1 = 'Already Played'; }
            elsif ( $col1 eq 'DROPBLOCKEDGENRE' ) {
                $col1 = 'Always Block Genre';
            }
            elsif ( $col1 eq 'DROPTSPLAYCOUNT' ) {
                $col1 = 'Blocked by Playcount';
            }
            elsif ( $col1 eq 'DROPTSRATING' ) { $col1 = 'Blocked by Rating'; }
            elsif ( $col1 eq 'DROPDUP' )      { $col1 = 'Duplicate Track'; }
            elsif ( $col1 eq 'DROPINQUEUE' )  { $col1 = 'Already in Playlist'; }

            if ( $col8 == -1 ) {
                $col8 = 'Never Played';
            }
            else {
                $col8 = localtime($col8);
            }

            if ( length($col10) == 0 ) { $col10 = "0"; }
            my $build =
"<a href=\"#\" onclick=\"return scCmd('"
              . $clientid
              . "','cmd:load','album_id:"
              . $col11
              . "');\">";
            my $build2 =
"<a href=\"#\" onclick=\"return scCmd('"
              . $clientid
              . "','cmd:add','album_id:"
              . $col11
              . "');\">";
            my $build3 =
_moreLink( $col3 )
              . "href=\"/clixmlbrowser/clicmd=browselibrary+items&amp;mode=tracks&amp;album_id="
              . $col11
              . "&amp;player="
              . $clientid
              . "/index.html?index=0\" data-album=\"$col11\" onclick=\"return scMore(this);\"><img src=\"/html/images/b_mmmix.gif\"  alt=\"More\" title=\"More\"></a>";
            my $build4 =
"<a href=\"#\" onclick=\"return scCmd('"
              . $clientid
              . "','cmd:add','track_id:"
              . $col12
              . "');\">";

            # THIS IS TRACKSTAT BUILD UP
            $line =
                $line
              . '<tr><td rowspan=9 class=pic><img width='
              . $sugarlviconsize
              . ' height='
              . $sugarlviconsize
              . " src=/music/"
              . $col10
              . "/cover_"
              . $sugarlviconsize . 'x'
              . $sugarlviconsize
              . '_o.jpg></td><td>'
              . $build
              . ' <img src="/html/images/b_play.gif" class="cmdLinkIcon" width="17" height="17" alt="Play Album" title="Play Album"></a> '
              . $build2
              . ' <img src="/html/images/b_add.gif" class="cmdLinkIcon" width="17" height="17" alt="Add Album" title="Add Album"></a> '
              . $build4
              . ' <img src="/plugins/SugarCube/HTML/images/sugarcube2_25x25.png" class="cmdLinkIcon" width="17" height="17" alt="Add Track" title="Add Track"></a> '
              . $build3
              . '</td></tr><tr><td class=txt>'
              . $col1
              . '</td></tr><tr><td style="vertical-align:middle">'
              . $col2
              . '</td></tr><tr><td style="vertical-align:middle">'
              . $col3
              . '</td></tr><tr><td style="vertical-align:middle">'
              . $col4
              . '</td></tr><tr><td style="vertical-align:middle">'
              . $col5
              . '</td></tr><tr><td style="vertical-align:middle">Playcount: '
              . $col6
              . '</td></tr><tr><td style="vertical-align:middle">Rating: '
              . $col7
              . '</td></tr><tr><td style="vertical-align:middle">Last Played: '
              . $col8
              . '</td></tr><tr><td colspan=2 class=end>&nbsp;</td></tr><tr><td colspan=2>&nbsp;</td></tr>';
        }
    }
    else {
        while ( $sth->fetch ) {
            my ( $col2, $col3, $col4, $col5 ) = _dec( $col2, $col3, $col4, $col5 );
            if ( $col1 eq 'DROPBLOCKEDARTIST' ) {
                $col1 = 'Always Block Artist';
            }
            elsif ( $col1 eq 'DROPARTIST' )       { $col1 = 'Recent Artist'; }
            elsif ( $col1 eq 'DROPALBUMS' )       { $col1 = 'Recent Album'; }
            elsif ( $col1 eq 'DROPTSLASTPLAYED' ) { $col1 = 'Recently Played'; }
            elsif ( $col1 eq 'DROPPLAYEDALREADY' ) { $col1 = 'Already Played'; }
            elsif ( $col1 eq 'DROPBLOCKEDGENRE' ) {
                $col1 = 'Always Block Genre';
            }
            elsif ( $col1 eq 'DROPTSPLAYCOUNT' ) {
                $col1 = 'Blocked by Playcount';
            }
            elsif ( $col1 eq 'DROPTSRATING' ) { $col1 = 'Blocked by Rating'; }
            elsif ( $col1 eq 'DROPDUP' )      { $col1 = 'Duplicate Track'; }
            elsif ( $col1 eq 'DROPINQUEUE' )  { $col1 = 'Already in Playlist'; }

            if ( length($col10) == 0 ) { $col10 = '0'; }

            my $build =
"<a href=\"#\" onclick=\"return scCmd('"
              . $clientid
              . "','cmd:load','album_id:"
              . $col11
              . "');\">";
            my $build2 =
"<a href=\"#\" onclick=\"return scCmd('"
              . $clientid
              . "','cmd:add','album_id:"
              . $col11
              . "');\">";
            my $build4 =
"<a href=\"#\" onclick=\"return scCmd('"
              . $clientid
              . "','cmd:add','track_id:"
              . $col12
              . "');\">";
            my $build3 =
_moreLink( $col3 )
              . "href=\"/clixmlbrowser/clicmd=browselibrary+items&amp;mode=tracks&amp;album_id="
              . $col11
              . "&amp;player="
              . $clientid
              . "/index.html?index=0\" data-album=\"$col11\" onclick=\"return scMore(this);\"><img src=\"/html/images/b_mmmix.gif\" alt=\"More\" title=\"More\"></a>";

            $line =
                $line
              . '<tr><td rowspan=7 class=pic><img width='
              . $sugarlviconsize
              . ' height='
              . $sugarlviconsize
              . " src=/music/"
              . $col10
              . "/cover_"
              . $sugarlviconsize . 'x'
              . $sugarlviconsize
              . '_o.jpg></td><td>'
              . $build
              . ' <img src="/html/images/b_play.gif" class="cmdLinkIcon" width="17" height="17" alt="Play Album" title="Play Album"></a> '
              . $build2
              . ' <img src="/html/images/b_add.gif" class="cmdLinkIcon" width="17" height="17" alt="Add Album" title="Add Album"></a> '
              . $build4
              . ' <img src="/plugins/SugarCube/HTML/images/sugarcube2_25x25.png" class="cmdLinkIcon" width="17" height="17" alt="Add Track" title="Add Track"></a> '
              . $build3
              . '</td></tr><tr><td class=txt>'
              . $col1
              . '</td></tr><tr><td style="vertical-align:middle">'
              . $col2
              . '</td></tr><tr><td style="vertical-align:middle">'
              . $col3
              . '</td></tr><tr><td style="vertical-align:middle">'
              . $col4
              . '</td></tr><tr><td style="vertical-align:middle">'
              . $col5
              . '</td></tr><tr><td colspan=2 class=end>&nbsp;</td></tr><tr><td colspan=2>&nbsp;</td></tr>';

        }
    }

    $sth->finish();
    return $line;
}

sub GrabHistory {
    my $client       = shift;
    my @myworkingset = ();
    my $clientid     = Slim::Player::Client::id($client);

    my $path ||= Slim::Utils::OSDetect::dirsFor('prefs');
    $path = catfile( $path, 'plugin', 'sugarcube.db' );

    my $dbh = DBI->connect("dbi:SQLite:$path")
      || die "Cannot connect: $DBI::errstr";
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    my $sth = $dbh->prepare(
"SELECT artist, track, album, genre, albumart, fullalbum FROM History WHERE client ='$clientid' ORDER BY id DESC"
    );
    $sth->execute();

    my $array_ref = $sth->fetchall_arrayref();
    foreach my $row (@$array_ref) {
        push @myworkingset,
          my ( $artist, $track, $album, $genre, $albumart, $fullalbum ) = _dec(@$row);
    }

    $sth->finish();
    return @myworkingset;
}

sub SaveHistory {
    my $client    = shift;
    my $artist    = shift;
    my $track     = shift;
    my $album     = shift;
    my $genre     = shift;
    my $albumart  = shift;
    my $fullalbum = shift;

    my $clientid = Slim::Player::Client::id($client);

    my $path ||= Slim::Utils::OSDetect::dirsFor('prefs');
    $path = catfile( $path, 'plugin', 'sugarcube.db' );

    my $dbh = DBI->connect("dbi:SQLite:$path")
      || die "Cannot connect: $DBI::errstr";
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    my $sql =
qq{INSERT INTO History (client, artist, track, album, genre, albumart, fullalbum) VALUES (?,?,?,?,?,?,?)};
    my $sth = $dbh->prepare($sql);
    $sth->bind_param( 1, $clientid,  SQL_VARCHAR );
    $sth->bind_param( 2, $artist,    SQL_VARCHAR );
    $sth->bind_param( 3, $track,     SQL_VARCHAR );
    $sth->bind_param( 4, $album,     SQL_VARCHAR );
    $sth->bind_param( 5, $genre,     SQL_VARCHAR );
    $sth->bind_param( 6, $albumart,  SQL_VARCHAR );
    $sth->bind_param( 7, $fullalbum, SQL_VARCHAR );

    $sth->execute;

    my $sth =
      $dbh->prepare("SELECT COUNT(*) FROM History WHERE client ='$clientid'");
    eval {
        $sth->execute();
        my $songIndex = undef;
        $sth->bind_col( 1, \$songIndex );
        if ( $sth->fetch() ) {
            if ( defined($songIndex) ) {
                if ( $songIndex > 30 ) {
                    for ( my $i = 0 ; $i < $songIndex - 30 ; $i++ ) {
                        my $sth = $dbh->prepare(
"delete from History where id in (select id from History order by id asc limit 1)"
                        );
                        $sth->execute();
                    }
                }
            }
        }
    };

    $sth->finish();
    return;
}

# Get number of seconds of track
sub get_track_length {
    my $client = shift;
    my $song   = shift;
    my $length;

    my $dbh           = Slim::Schema->storage->dbh();
    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    $dbh->sqlite_busy_timeout( $sqlitetimeout * 1000 );

    my $sth = $dbh->prepare('SELECT secs FROM tracks WHERE tracks.url = ?');
    $sth->execute($song);
    $sth->bind_col( 1, \$length );
    if ( $sth->fetch() ) {
        $length = Slim::Utils::Unicode::utf8decode( $length, 'utf8' );
    }
    $sth->finish();
    return ($length);

}

# =====================================================================
# Smart Pick (2026-12)
# Uses the MusicIP similarity order together with the rating:
#   - candidates keep MusicIP's order (most similar first)
#   - hard floor: minimum stars, no repeat within N days
#   - weighted random pick: similarity weight x rating weight
#   - rated, mood-aware random fallback instead of plain random
# Ratings come from TrackStat (track_statistics) if present (and the rating
# source is not "LMS only"), otherwise
# from LMS (tracks_persistent). Stars = floor((rating + 10) / 20), exactly as
# TrackStat shows them on its 5-star scale: 0-9 unrated, 10-29 = 1, 30-49 = 2,
# 50-69 = 3, 70-89 = 4, 90-100 = 5. A half star counts up (70 = 3.5 -> 4).
# =====================================================================

my %SMART_DEFAULTS = (
    sugarcube_smartpick    => 1,     # 1 = Smart Pick on, 0 = original behaviour
    sugarcube_minstars     => 3,     # hard floor 0..5 (0 = off)
    sugarcube_maxstars     => 5,     # upper limit 1..5 (5 = off)
    sugarcube_unratedstars => 3,     # unrated tracks count as this many stars
    sugarcube_ratingweight => 2,     # 0 = rating ignored in the pick, 2 = strong
    sugarcube_simfocus     => 10,    # 0 = always the most similar track
    sugarcube_norepeatdays => 14,    # no repeat within N days (0 = off)
    sugarcube_seedguard    => 1,     # seed from last good track if current is below floor
    sugarcube_rhythm_fast  => 0,     # mood rhythm: m Fast tracks ...
    sugarcube_rhythm_slow  => 0,     # ... then n Slow tracks (both > 0 = on)
    sugarcube_rhythm_jitter => 0,    # 1 = phase length varies by +-1
    sugarcube_rhythm_source => 0,    # 0 = Slow/Fast genre tags, 1 = two anchor tracks (no tags needed)
    sugarcube_anchor_guard  => 1,    # anchor mode: skip tracks near the other anchor
    sugarcube_anchor_tagguard => 1,  # anchor mode: if both anchors carry Slow/Fast, also check the tag
    sugarcube_anchor_reseed => 6,    # anchor mode: every k-th track of a thread mixes from its anchor (0 = off)
);
my %SMART_TEXT_DEFAULTS = (
    sugarcube_rhythm_subset => '',   # MusicIP filter prefix, e.g. "80er" -> "80er Slow"
    sugarcube_anchor_a      => '',   # anchor track (url) of thread A
    sugarcube_anchor_b      => '',   # anchor track (url) of thread B
);
my @MOOD_GENRES = qw(slow fast);
my %tableProbe;

sub smartDefaults { return {%SMART_DEFAULTS}; }

sub smartPrefs {
    my $client = shift;
    my %p;
    foreach my $k ( keys %SMART_DEFAULTS ) {
        my $v = $client ? $prefs->client($client)->get($k) : undef;
        $p{$k} =
          ( defined $v && $v =~ /^\d+$/ ) ? $v : $SMART_DEFAULTS{$k};
    }
    return \%p;
}

# Version of this plugin as LMS read it from install.xml (single source).
sub scVersion {
    my $d = eval { Slim::Utils::PluginManager->dataForPlugin('Plugins::SugarCube::Plugin') };
    return ( $d && $d->{version} ) ? $d->{version} : '?';
}

# TrackStat/LMS rating -> stars, as TrackStat's 5-star display:
# floor((rating + 10) / 20). Below 10 = unrated (undef).
# Rating 10 is 1 star; it marks a duplicate only if the setting is on
# (see isDuplicateRating), and starsAllowed checks that first.
sub ratingToStars {
    my $r = shift;
    return undef if !defined $r || $r !~ /^-?\d+(?:\.\d+)?$/ || $r < 10;
    my $s = int( ( $r + 10 ) / 20 );
    $s = 5 if $s > 5;
    $s = 1 if $s < 1;
    return $s;
}

# Server-wide setting "rating 10 = duplicate" (off by default): a personal
# convention to keep duplicates apart from unrated tracks until clean-up.
sub duplicateRuleOn {
    my $v = $prefs->get('sugarcube_dupe10');
    return ( defined $v && $v eq '1' ) ? 1 : 0;
}

sub isDuplicateRating {
    my $r = shift;
    return 0 unless duplicateRuleOn();
    return ( defined $r && $r =~ /^\d+$/ && $r == 10 ) ? 1 : 0;
}

# stars of a rating within the player's min..max window? (duplicates never)
sub starsAllowed {
    my ( $sp, $rating ) = @_;
    return 0 if isDuplicateRating($rating);
    my $s = ratingToStars($rating);
    $s = $sp->{sugarcube_unratedstars} unless defined $s;
    my $min = $sp->{sugarcube_minstars};
    my $max = $sp->{sugarcube_maxstars} || 5;
    return 0 if $min > 0 && $s < $min;
    return 0 if $max < 5 && $s > $max;
    return 1;
}

sub smartText {
    my ( $client, $key ) = @_;
    my $v = $client ? $prefs->client($client)->get($key) : undef;
    $v = $SMART_TEXT_DEFAULTS{$key} unless defined $v;
    $v = '' unless defined $v;
    $v =~ s/^\s+|\s+$//g;
    return $v;
}
sub smartTextDefaults { return {%SMART_TEXT_DEFAULTS}; }

# "Artist - Title" for a track url (for status / settings page)
sub trackLabel {
    my $url = shift;
    return '' unless defined $url && $url ne '';
    my @m = _dec( fetchCandidates( undef, [$url] ) );
    return $url unless @m;
    return ( defined $m[4] ? $m[4] : '?' ) . ' - ' . ( defined $m[1] ? $m[1] : '?' );
}

# anchor statistics per player: queued tracks whose Slow/Fast tag matches
# the anchor's tag (measurement of the tag-free mode)
sub anchorStats {
    my $client = shift;
    my $s = $prefs->client($client)->get('sugarcube_anchor_stats');
    return ref $s eq 'HASH' ? {%$s} : { match => 0, mismatch => 0, untagged => 0, guarded => 0 };
}
sub anchorStatsAdd {
    my ( $client, $key, $n ) = @_;
    my $s = anchorStats($client);
    $s->{$key} = ( $s->{$key} || 0 ) + ( defined $n ? $n : 1 );
    $prefs->client($client)->set( 'sugarcube_anchor_stats', $s );
}
sub anchorStatsReset {
    my $client = shift;
    $prefs->client($client)->set( 'sugarcube_anchor_stats',
        { match => 0, mismatch => 0, untagged => 0, guarded => 0 } );
}

sub isMoodGenre {
    my $g = lc( defined $_[0] ? $_[0] : '' );
    return scalar grep { $_ eq $g } @MOOD_GENRES;
}

sub _scdb {
    my $path = catfile( Slim::Utils::OSDetect::dirsFor('prefs'),
        'plugin', 'sugarcube.db' );
    my $dbh = DBI->connect("dbi:SQLite:$path")
      || die "Cannot connect: $DBI::errstr";
    $dbh->sqlite_busy_timeout( ( $prefs->get('sqlitetimeout') || 30 ) * 1000 );
    return $dbh;
}

sub _lmsdb {
    my $dbh = Slim::Schema->storage->dbh();
    $dbh->sqlite_busy_timeout( ( $prefs->get('sqlitetimeout') || 30 ) * 1000 );
    return $dbh;
}

# names read from a database are UTF-8 bytes; decode them for comparison
# with the settings and for the web pages
sub _dec {
    return map {
        my $x = $_;
        utf8::decode($x) if defined $x && !utf8::is_utf8($x);
        $x
    } @_;
}

sub _hasTable {
    my ( $dbh, $table ) = @_;
    return $tableProbe{$table} if defined $tableProbe{$table};
    my $ok = eval {
        local $dbh->{PrintError} = 0;
        local $dbh->{RaiseError} = 1;
        $dbh->selectrow_array("SELECT 1 FROM $table LIMIT 1");
        1;
    } ? 1 : 0;
    $tableProbe{$table} = $ok;
    $log->info( "SugarCube SmartPick: table $table "
          . ( $ok ? 'available' : 'not available' ) );
    return $ok;
}

# Rating source (server-wide): 0 = automatic (TrackStat if its table exists,
# otherwise LMS), 1 = LMS only (tracks_persistent, e.g. Ratings Light).
sub ratingSource {
    my $v = $prefs->get('sugarcube_ratingsource');
    return ( defined $v && $v eq '1' ) ? 1 : 0;
}

# The old "Enable TrackStat" option joins track_statistics directly; with
# rating source "LMS only" it is ignored.
sub useTrackStat {
    return ( $prefs->get('sugarlvTS') && !ratingSource() ) ? 1 : 0;
}

# Returns (joins, rating expr, playcount expr, lastplayed expr)
sub _ratingSQL {
    my $dbh = shift;
    my $ts  = ratingSource() ? 0 : _hasTable( $dbh, 'track_statistics' );
    my $tp  = _hasTable( $dbh, 'tracks_persistent' );
    my @j;
    # one row per track even if a statistics table holds several rows for it
    push @j, 'LEFT JOIN (SELECT url, MAX(rating) AS rating, MAX(playCount) AS playCount, '
      . 'MAX(lastPlayed) AS lastPlayed FROM track_statistics GROUP BY url) ts ON (ts.url = tracks.url)'
      if $ts;
    push @j, 'LEFT JOIN (SELECT urlmd5, MAX(rating) AS rating, MAX(playCount) AS playCount, '
      . 'MAX(lastPlayed) AS lastPlayed FROM tracks_persistent GROUP BY urlmd5) tp ON (tp.urlmd5 = tracks.urlmd5)'
      if $tp;
    my ( $r, $pc, $lp ) = ( 'NULL', 'NULL', 'NULL' );
    if ( $ts && $tp ) {
        $r  = 'COALESCE(NULLIF(ts.rating,0), tp.rating)';
        $pc = 'COALESCE(ts.playCount, tp.playCount)';
        $lp = 'MAX(COALESCE(ts.lastPlayed,0), COALESCE(tp.lastPlayed,0))';
    }
    elsif ($ts) {
        ( $r, $pc, $lp ) = ( 'ts.rating', 'ts.playCount', 'ts.lastPlayed' );
    }
    elsif ($tp) {
        ( $r, $pc, $lp ) = ( 'tp.rating', 'tp.playCount', 'tp.lastPlayed' );
    }
    # force numeric comparison (a text value would compare greater than any number)
    ( $r, $pc, $lp ) = map { $_ eq 'NULL' ? $_ : "CAST($_ AS INTEGER)" } ( $r, $pc, $lp );
    return ( join( ' ', @j ), $r, $pc, $lp );
}

my $ARTIST_SQL =
"(SELECT contributors.name FROM contributor_track ct JOIN contributors ON (contributors.id = ct.contributor) WHERE ct.track = tracks.id AND ct.role IN (1,6) ORDER BY ct.role LIMIT 1)";

sub _genresById {
    my ( $dbh, @ids ) = @_;
    my %g;
    return \%g unless @ids;
    my $rows = $dbh->selectall_arrayref(
            "SELECT genre_track.track, genres.name FROM genre_track "
          . "JOIN genres ON (genres.id = genre_track.genre) "
          . "WHERE genre_track.track IN ("
          . join( ',', ('?') x @ids ) . ")",
        undef, @ids
    ) || [];
    push @{ $g{ $_->[0] } }, $_->[1] foreach @$rows;
    foreach my $id ( keys %g ) {    # base genres first, mood last
        my @all = @{ $g{$id} };
        $g{$id} = [ ( grep { !isMoodGenre($_) } @all ),
            ( grep { isMoodGenre($_) } @all ) ];
    }
    return \%g;
}

# Metadata for the MusicIP result, in MusicIP order (most similar first).
# Flat list, 11 fields per track, as expected by myworkingset():
# url, title, album, genres, artist, playcount, rating, lastplayed, cover, albumid, trackid
sub fetchCandidates {
    my ( $client, $urls ) = @_;
    my ( %rank, @uniq );
    foreach my $u ( @{ $urls || [] } ) {
        next if !defined $u || $u eq '' || exists $rank{$u};
        $rank{$u} = scalar @uniq;
        push @uniq, $u;
    }
    return () unless @uniq;

    my @out;
    eval {
        my $dbh = _lmsdb();
        my ( $joins, $r, $pc, $lp ) = _ratingSQL($dbh);
        my $rows = $dbh->selectall_arrayref(
                "SELECT tracks.url, tracks.title, albums.title, $ARTIST_SQL, "
              . "$pc, $r, $lp, tracks.coverid, tracks.album, tracks.id "
              . "FROM tracks LEFT JOIN albums ON (tracks.album = albums.id) $joins "
              . "WHERE tracks.url IN ("
              . join( ',', ('?') x @uniq ) . ")",
            undef, @uniq
        ) || [];
        my $g = _genresById( $dbh, map { $_->[9] } @$rows );
        foreach my $row (
            sort {
                ( exists $rank{ $a->[0] } ? $rank{ $a->[0] } : 1e9 )
                  <=> ( exists $rank{ $b->[0] } ? $rank{ $b->[0] } : 1e9 )
            } @$rows
          )
        {
            push @out, $row->[0], $row->[1], $row->[2],
              join( ';', @{ $g->{ $row->[9] } || [] } ),
              $row->[3], $row->[4], $row->[5], $row->[6], $row->[7],
              $row->[8], $row->[9];
        }
        1;
    } or $log->error("SugarCube fetchCandidates failed: $@");
    $log->debug( "SmartPick: "
          . ( scalar(@out) / 11 ) . " of "
          . scalar(@uniq)
          . " MusicIP tracks found in LMS\n" );
    return @out;
}

# Whole WorkingSet of this player in MusicIP order, with drop status
sub getPool {
    my $client   = shift;
    my $clientid = Slim::Player::Client::id($client);
    my $dbh      = _scdb();
    my $rows     = $dbh->selectall_arrayref(
"SELECT temptrack AS url, SCtrack AS title, SCalbum AS album, SCgenres AS genres, SCartist AS artist, SCplaycount AS playcount, SCrating AS rating, SClastplayed AS lastplayed, cover, album AS albumid, trackingno AS status FROM WorkingSet WHERE client = ? ORDER BY id ASC",
        { Slice => {} }, $clientid
    ) || [];
    $dbh->disconnect;
    foreach my $r (@$rows) {
        @$r{qw(title album genres artist)} = _dec( @$r{qw(title album genres artist)} );
    }
    return $rows;
}

sub DropLowRating {
    my $client = shift;
    my $sp     = smartPrefs($client);
    my $clientid = Slim::Player::Client::id($client);
    my $dbh      = _scdb();
    my $rows     = $dbh->selectall_arrayref(
"SELECT id, SCrating FROM WorkingSet WHERE client = ? AND trackingno = 'OK'",
        undef, $clientid
    ) || [];
    my $upd = $dbh->prepare(
        "UPDATE WorkingSet SET trackingno = 'DROPTSRATING' WHERE id = ?");
    my $dup = $dbh->prepare(
        "UPDATE WorkingSet SET trackingno = 'DROPDUP' WHERE id = ?");
    foreach my $row (@$rows) {
        if    ( isDuplicateRating( $row->[1] ) ) { $dup->execute( $row->[0] ); }
        elsif ( !starsAllowed( $sp, $row->[1] ) ) { $upd->execute( $row->[0] ); }
    }
    $upd->finish();
    $dup->finish();
    $dbh->disconnect;
}

sub DropRecentlyPlayed {
    my $client = shift;
    my $days   = smartPrefs($client)->{sugarcube_norepeatdays};
    return if $days <= 0;
    my $dbh = _scdb();
    $dbh->do(
"UPDATE WorkingSet SET trackingno = 'DROPTSLASTPLAYED' WHERE client = ? AND trackingno = 'OK' AND CAST(SClastplayed AS INTEGER) > "
          . int( time() - $days * 86400 ),
        undef, Slim::Player::Client::id($client)
    );
    $dbh->disconnect;
}

# URLs of everything currently in this player's playlist
sub _playlistUrls {
    my $client = shift;
    my @urls;
    eval {
        my $n = Slim::Player::Playlist::count($client) || 0;
        for my $i ( 0 .. $n - 1 ) {
            my $s = Slim::Player::Playlist::song( $client, $i );
            my $u = ( ref $s && eval { $s->can('url') } ) ? $s->url : $s;
            push @urls, $u if defined $u && $u ne '';
        }
        1;
    } or $log->error("SugarCube _playlistUrls failed: $@");
    return @urls;
}

# Hard: a track that is already in the playlist is never queued again
sub DropQueued {
    my $client = shift;
    my %inList = map { $_ => 1 } _playlistUrls($client);
    return unless %inList;
    my $dbh  = _scdb();
    my $rows = $dbh->selectall_arrayref(
"SELECT id, temptrack FROM WorkingSet WHERE client = ? AND trackingno = 'OK'",
        undef, Slim::Player::Client::id($client)
    ) || [];
    my $upd = $dbh->prepare(
        "UPDATE WorkingSet SET trackingno = 'DROPINQUEUE' WHERE id = ?");
    foreach (@$rows) { $upd->execute( $_->[0] ) if $inList{ $_->[1] }; }
    $upd->finish();
    $dbh->disconnect;
}

# Soft: artists/albums already waiting in the playlist count as recently played
sub DropQueuedArtistsAlbums {
    my $client = shift;
    my @urls   = _playlistUrls($client);
    return unless @urls;
    my @meta = fetchCandidates( $client, \@urls );
    my ( %art, %alb );
    for ( my $i = 0 ; $i < @meta ; $i += 11 ) {
        $art{ $meta[ $i + 4 ] } = 1 if defined $meta[ $i + 4 ] && $meta[ $i + 4 ] ne '';
        $alb{ $meta[ $i + 2 ] } = 1 if defined $meta[ $i + 2 ] && $meta[ $i + 2 ] ne '';
    }
    my $vaOk = $prefs->client($client)->get('sugarcube_vartist');
    delete $art{$_} for grep { $vaOk && lc($_) eq 'various artists' } keys %art;
    my $dbh  = _scdb();
    my $rows = $dbh->selectall_arrayref(
"SELECT id, SCartist, SCalbum FROM WorkingSet WHERE client = ? AND trackingno = 'OK'",
        undef, Slim::Player::Client::id($client)
    ) || [];
    my $ua = $dbh->prepare("UPDATE WorkingSet SET trackingno = 'DROPARTIST' WHERE id = ?");
    my $ul = $dbh->prepare("UPDATE WorkingSet SET trackingno = 'DROPALBUMS' WHERE id = ?");
    foreach (@$rows) {
        if    ( defined $_->[1] && $art{ $_->[1] } ) { $ua->execute( $_->[0] ); }
        elsif ( defined $_->[2] && $alb{ $_->[2] } ) { $ul->execute( $_->[0] ); }
    }
    $ua->finish();
    $ul->finish();
    $dbh->disconnect;
}

# ---------------------------------------------------------------------
# Mood rhythm helpers (6.12)
# ---------------------------------------------------------------------

# mood ('fast'/'slow') from a genre string "Pop;Slow" or an arrayref
sub moodOf {
    my $g = shift;
    my @g = ref $g ? @$g : split( /\s*;\s*/, defined $g ? $g : '' );
    foreach (@g) { return lc($_) if isMoodGenre($_); }
    return undef;
}

sub baseGenres {
    my $g = shift;
    my @g = ref $g ? @$g : split( /\s*;\s*/, defined $g ? $g : '' );
    return grep { $_ ne '' && !isMoodGenre($_) } @g;
}

# SQL clauses for the player's star window (duplicates never, if the rule is on).
# Mirrors ratingToStars: stars = floor((R + 10) / 20), unrated below 10, so
#   stars >= min  <=>  R >= 20*min - 10
#   stars <= max  <=>  R <  20*max + 10   (max = 5: no upper limit)
sub _ratingWhere {
    my ( $sp, $r ) = @_;
    return () if $r eq 'NULL';
    my $min = $sp->{sugarcube_minstars};
    my $max = $sp->{sugarcube_maxstars} || 5;
    my $unr = $sp->{sugarcube_unratedstars};
    my $lo  = $min > 0 ? 20 * $min - 10 : 10;
    my $R   = "COALESCE($r,0)";
    my $rated = "$R >= 10 AND $R >= $lo"
      . ( $max < 5 ? " AND $R < " . ( 20 * $max + 10 ) : "" );
    my $unratedOk = ( ( $min <= 0 || $unr >= $min ) && $unr <= $max ) ? 1 : 0;
    my @w;
    push @w, "$R <> 10" if duplicateRuleOn();
    push @w, "( ($rated)" . ( $unratedOk ? " OR $R < 10" : "" ) . " )";
    return @w;
}

# Seed for a mood thread when none is known yet: the most recently heard
# track of that mood within the star window, preferring the same base genre.
# It is only a starting point for MusicIP, it is not queued.
sub findMoodSeed {
    my ( $client, $mood, $base, $exclude ) = @_;
    my $sp = smartPrefs($client);
    my %ex = %{ $exclude || {} };
    my %b  = map { lc($_) => 1 } @{ $base || [] };
    my $pick;
    eval {
        my $dbh = _lmsdb();
        my ( $joins, $r, $pc, $lp ) = _ratingSQL($dbh);
        my @where = (
            "tracks.url LIKE 'file:%'",
"tracks.id IN (SELECT genre_track.track FROM genre_track JOIN genres ON (genres.id = genre_track.genre) WHERE lower(genres.name) = ?)",
            _ratingWhere( $sp, $r )
        );
        my $order = $lp ne 'NULL' ? "COALESCE($lp,0) DESC" : "random()";
        my $rows  = $dbh->selectall_arrayref(
                "SELECT tracks.url, tracks.id FROM tracks $joins WHERE "
              . join( ' AND ', @where )
              . " ORDER BY $order LIMIT 60",
            undef, lc($mood)
        ) || [];
        my @ok = grep { !$ex{ $_->[0] } } @$rows;
        return 1 unless @ok;
        if (%b) {
            my $g = _genresById( $dbh, map { $_->[1] } @ok );
            foreach my $row (@ok) {
                if ( grep { $b{ lc($_) } } @{ $g->{ $row->[1] } || [] } ) {
                    $pick = $row->[0];
                    last;
                }
            }
        }
        $pick ||= $ok[0][0];
        1;
    } or $log->error("SugarCube findMoodSeed failed: $@");
    return $pick;
}

# Can this url be queued now? (stars window, no repeat, not in playlist,
# not remembered as played, artist not always-blocked)
sub eligibleUrl {
    my ( $client, $url ) = @_;
    my $sp   = smartPrefs($client);
    my @m    = fetchCandidates( $client, [$url] );
    return undef unless @m;
    return undef unless starsAllowed( $sp, $m[6] );
    my $days = $sp->{sugarcube_norepeatdays};
    return undef
      if $days > 0 && ( $m[7] || 0 ) > time() - $days * 86400;
    my %inList = map { $_ => 1 } _playlistUrls($client);
    return undef if $inList{$url};
    my %blockA = map { $_ => 1 } grep { defined $_ && $_ ne '' }
      map { $prefs->client($client)->get($_) }
      qw(scblockartist_always scblockartist_alwaystwo scblockartist_alwaysthree);
    return undef if defined $m[4] && $blockA{ $m[4] };
    my $sdb = _scdb();
    my %played = map { lc($_) => 1 } @{
        $sdb->selectcol_arrayref( "SELECT track FROM TrackTracker WHERE client = ?",
            undef, Slim::Player::Client::id($client) ) || []
    };
    $sdb->disconnect;
    return undef if $played{ lc($url) }
      || $played{ lc( Plugins::SugarCube::Plugin::dirtyencoder(
                Slim::Utils::Misc::pathFromFileURL($url) ) ) };
    return {
        url    => $m[0], title  => $m[1], album   => $m[2], genres => $m[3],
        artist => $m[4], rating => $m[6], cover   => $m[8], albumid => $m[9]
    };
}

sub _bridgeTable {
    my $dbh = shift;
    $dbh->do(
"CREATE TABLE IF NOT EXISTS Bridges (url TEXT PRIMARY KEY, mood, basegenre, hits INTEGER, lastseen INTEGER)"
    );
}

# Remember tracks of the other mood that MusicIP placed into a mix:
# natural crossovers between Fast and Slow
sub recordBridges {
    my ( $client, $pool, $seedMood ) = @_;
    return unless $seedMood;
    my @b = grep {
        my $m = moodOf( $_->{genres} );
        $m && $m ne $seedMood && !isDuplicateRating( $_->{rating} )
    } @$pool;
    return unless @b;
    my $dbh = _scdb();
    _bridgeTable($dbh);
    my $ins = $dbh->prepare(
        "INSERT OR IGNORE INTO Bridges (url, mood, basegenre, hits, lastseen) VALUES (?,?,?,0,0)");
    my $upd = $dbh->prepare(
        "UPDATE Bridges SET hits = hits + 1, lastseen = ?, mood = ?, basegenre = ? WHERE url = ?");
    foreach my $row (@b) {
        my $m = moodOf( $row->{genres} );
        my ($bg) = baseGenres( $row->{genres} );
        $ins->execute( $row->{url}, $m, $bg );
        $upd->execute( time(), $m, $bg, $row->{url} );
    }
    $log->info( "SugarCube rhythm: " . scalar(@b) . " bridge track(s) recorded\n" );
    $dbh->disconnect;
}

# A collected bridge into $mood that can be queued now
sub pickBridge {
    my ( $client, $mood, $base ) = @_;
    my %b   = map { lc($_) => 1 } @{ $base || [] };
    my $dbh = _scdb();
    _bridgeTable($dbh);
    my $rows = $dbh->selectall_arrayref(
"SELECT url, basegenre FROM Bridges WHERE mood = ? ORDER BY hits DESC, lastseen DESC LIMIT 40",
        undef, $mood
    ) || [];
    $dbh->disconnect;
    my @order = (
        ( grep { defined $_->[1] && $b{ lc( $_->[1] ) } } @$rows ),
        ( grep { !( defined $_->[1] && $b{ lc( $_->[1] ) } ) } @$rows )
    );
    foreach my $row (@order) {
        my $e = eligibleUrl( $client, $row->[0] );
        return $e if $e;
    }
    return undef;
}

# ---------------------------------------------------------------------
# Profiles (6.12): named sets of player settings, stored server-wide
# ---------------------------------------------------------------------
my @PROFILE_EXTRA = qw(sugarcube_mix_type sugarcube_filteractive sugarcube_style
  sugarcube_variety sugarcube_album_song);

sub profileKeys {
    return ( sort( keys %SMART_DEFAULTS ), sort( keys %SMART_TEXT_DEFAULTS ),
        @PROFILE_EXTRA );
}

sub _profiles {
    my $p = $prefs->get('sugarcube_profiles');
    return ref $p eq 'HASH' ? {%$p} : {};
}

sub profileNames { return sort { lc($a) cmp lc($b) } keys %{ _profiles() }; }

sub profileGet { my $p = _profiles(); return $p->{ $_[0] }; }

sub profileSave {
    my ( $client, $name ) = @_;
    return 0 unless defined $name && $name =~ /\S/;
    $name =~ s/^\s+|\s+$//g;
    my %v;
    my $sp = smartPrefs($client);
    foreach my $k ( profileKeys() ) {
        my $val =
            exists $sp->{$k}                  ? $sp->{$k}
          : exists $SMART_TEXT_DEFAULTS{$k}   ? smartText( $client, $k )
          :                                     $prefs->client($client)->get($k);
        $v{$k} = defined $val ? "$val" : '';
    }
    my $all = _profiles();
    $all->{$name} = \%v;
    $prefs->set( 'sugarcube_profiles', $all );
    $prefs->client($client)->set( 'sugarcube_profile_active', $name );
    $log->info("SugarCube: profile '$name' saved\n");
    return 1;
}

sub profileApply {
    my ( $client, $name ) = @_;
    my $p = profileGet($name);
    return 0 unless $p;
    foreach my $k ( profileKeys() ) {
        next unless exists $p->{$k};
        $prefs->client($client)->set( $k, $p->{$k} );
    }
    $prefs->client($client)->set( 'sugarcube_profile_active', $name );
    $log->info("SugarCube: profile '$name' applied\n");
    return 1;
}

sub profileDelete {
    my $name = shift;
    my $all  = _profiles();
    return 0 unless exists $all->{$name};
    delete $all->{$name};
    $prefs->set( 'sugarcube_profiles', $all );
    return 1;
}

# set a single setting (used by the CLI / desktop app); whitelisted keys only
sub settingSet {
    my ( $client, $key, $value ) = @_;
    my %ok = map { $_ => 1 } ( profileKeys(), 'sugarcube_status' );
    return 0 unless $ok{$key};
    $value = '' unless defined $value;
    if ( exists $SMART_DEFAULTS{$key} || $key eq 'sugarcube_status' ) {
        return 0 unless $value =~ /^\d+$/;
    }
    $prefs->client($client)->set( $key, $value );
    return 1;
}

# Weighted pick from the pool. $allowSoft also accepts tracks dropped only
# because their artist/album was played recently (still similar and rated).
sub smartPick {
    my ( $client, $pool, $allowSoft ) = @_;
    my $sp  = smartPrefs($client);
    my $tau = $sp->{sugarcube_simfocus};
    my $k   = $sp->{sugarcube_ratingweight};
    my $unr = $sp->{sugarcube_unratedstars};
    my %ok  = ( OK => 1 );
    @ok{qw(DROPARTIST DROPALBUMS)} = ( 1, 1 ) if $allowSoft;

    my ( @cand, @w );
    my $sum = 0;
    for my $i ( 0 .. $#{$pool} ) {
        my $row = $pool->[$i];
        next unless $ok{ $row->{status} || '' };
        return $row if $tau <= 0;    # strictly the most similar one
        my $stars = ratingToStars( $row->{rating} );
        $stars = $unr unless defined $stars;
        $stars = 0.5 if $stars < 0.5;
        my $w = exp( -$i / $tau ) * ( ( $stars / 5 )**$k );
        push @cand, $row;
        push @w,    $w;
        $sum += $w;
    }
    return undef unless @cand;
    my $x = rand($sum);
    for my $j ( 0 .. $#cand ) {
        $x -= $w[$j];
        if ( $x <= 0 ) {
            $log->debug( "SmartPick: chose "
                  . ( $cand[$j]{title} || '' ) . " out of "
                  . scalar(@cand)
                  . ( $allowSoft ? " (relaxed)" : "" )
                  . "\n" );
            return $cand[$j];
        }
    }
    return $cand[-1];
}

# All genres of a track (by LMS url)
sub getGenres {
    my $url = shift;
    my @g;
    eval {
        my $dbh = _lmsdb();
        my $r   = $dbh->selectcol_arrayref(
"SELECT genres.name FROM tracks JOIN genre_track ON (genre_track.track = tracks.id) JOIN genres ON (genres.id = genre_track.genre) WHERE tracks.url = ?",
            undef, $url
        );
        @g = @{ $r || [] };
        1;
    } or $log->error("SugarCube getGenres failed: $@");
    return @g;
}

# Stars of a track (by LMS url), undef if unrated/unknown
sub getTrackStars {
    my $url = shift;
    my $stars;
    eval {
        my $dbh = _lmsdb();
        my ( $joins, $r ) = _ratingSQL($dbh);
        my ($rating) =
          $dbh->selectrow_array( "SELECT $r FROM tracks $joins WHERE tracks.url = ?",
            undef, $url );
        $stars = ratingToStars($rating);
        1;
    } or $log->error("SugarCube getTrackStars failed: $@");
    return $stars;
}

# Rated random track. Options:
#   anyGenres => [..]  track must have at least one of these genres
#   allGenres => [..]  track must have all of these (used for Slow/Fast)
# Respects min stars, no-repeat days, blocked genres/artists, and avoids
# recently played tracks/artists/albums of this player where possible.
# Returns (url, artist, title, album, genres, coverid, albumid) or ().
sub getRatedRandom {
    my ( $client, %opt ) = @_;
    my $sp = smartPrefs($client);
    my @res;
    eval {
        my $dbh = _lmsdb();
        my ( $joins, $r, $pc, $lp ) = _ratingSQL($dbh);
        my ( @where, @bind );
        push @where, "tracks.url LIKE 'file:%'";

        push @where, _ratingWhere( $sp, $r );
        my $days = $sp->{sugarcube_norepeatdays};
        if ( $days > 0 && $lp ne 'NULL' ) {
            # inline integer: a bound value would be compared as text
            push @where,
              "COALESCE($lp,0) < " . int( time() - $days * 86400 );
        }
        my @any = grep { defined $_ && $_ ne '' } @{ $opt{anyGenres} || [] };
        if (@any) {
            push @where,
"tracks.id IN (SELECT genre_track.track FROM genre_track JOIN genres ON (genres.id = genre_track.genre) WHERE lower(genres.name) IN ("
              . join( ',', ('?') x @any ) . "))";
            push @bind, map { lc } @any;
        }
        foreach my $g ( grep { defined $_ && $_ ne '' } @{ $opt{allGenres} || [] } ) {
            push @where,
"tracks.id IN (SELECT genre_track.track FROM genre_track JOIN genres ON (genres.id = genre_track.genre) WHERE lower(genres.name) = ?)";
            push @bind, lc($g);
        }
        my @blockG = map { lc($_) }
          grep { defined $_ && $_ ne '' && $_ ne '0' && $_ ne '(None)' }
          map  { $prefs->client($client)->get($_) }
          qw(scblockgenre_always scblockgenre_alwaystwo scblockgenre_alwaysthree);
        push @blockG, 'xmas', 'christmas'
          if $prefs->get('sugarxmas') && ( localtime() )[4] != 11;
        if (@blockG) {
            push @where,
"tracks.id NOT IN (SELECT genre_track.track FROM genre_track JOIN genres ON (genres.id = genre_track.genre) WHERE lower(genres.name) IN ("
              . join( ',', ('?') x @blockG ) . "))";
            push @bind, @blockG;
        }

        my $rows = $dbh->selectall_arrayref(
                "SELECT tracks.url, $ARTIST_SQL, tracks.title, albums.title, "
              . "tracks.coverid, tracks.album, tracks.id, $r "
              . "FROM tracks LEFT JOIN albums ON (tracks.album = albums.id) $joins WHERE "
              . join( ' AND ', @where )
              . " ORDER BY random() LIMIT 200",
            undef, @bind
        ) || [];
        return 1 unless @$rows;
        @$_[ 1 .. 3 ] = _dec( @$_[ 1 .. 3 ] ) foreach @$rows;

        # Player memory from sugarcube.db
        my $clientid = Slim::Player::Client::id($client);
        my $sdb      = _scdb();
        my %playedT  = map { lc($_) => 1 } @{
            $sdb->selectcol_arrayref(
                "SELECT track FROM TrackTracker WHERE client = ?",
                undef, $clientid ) || []
        };
        my %recentA = map { $_ => 1 } _dec( @{
            $sdb->selectcol_arrayref(
                "SELECT SCartist FROM ArtistTracker WHERE client = ?",
                undef, $clientid ) || []
        } );
        my %recentL = map { $_ => 1 } _dec( @{
            $sdb->selectcol_arrayref(
                "SELECT SCalbum FROM AlbumTracker WHERE client = ?",
                undef, $clientid ) || []
        } );
        $sdb->disconnect;
        my %blockA = map { $_ => 1 }
          grep { defined $_ && $_ ne '' }
          map  { $prefs->client($client)->get($_) }
          qw(scblockartist_always scblockartist_alwaystwo scblockartist_alwaysthree);

        my %inList = map { $_ => 1 } _playlistUrls($client);
        my @base = grep {
                 !$inList{ $_->[0] }
              && !$playedT{ lc( $_->[0] ) }
              && !$playedT{ lc( Plugins::SugarCube::Plugin::dirtyencoder(
                        Slim::Utils::Misc::pathFromFileURL( $_->[0] ) ) ) }
              && !( defined $_->[1] && $blockA{ $_->[1] } )
        } @$rows;
        my @fresh = grep {
            !( defined $_->[1] && $recentA{ $_->[1] } )
              && !( defined $_->[3] && $recentL{ $_->[3] } )
        } @base;
        my $list = @fresh ? \@fresh : \@base;
        return 1 unless @$list;

        # weight by rating
        my $k   = $sp->{sugarcube_ratingweight};
        my $unr = $sp->{sugarcube_unratedstars};
        my ( @w, $sum );
        foreach my $row (@$list) {
            my $s = ratingToStars( $row->[7] );
            $s = $unr unless defined $s;
            $s = 0.5 if $s < 0.5;
            my $w = ( $s / 5 )**$k;
            push @w, $w;
            $sum += $w;
        }
        my $x    = rand($sum);
        my $pick = $list->[-1];
        for my $j ( 0 .. $#$list ) {
            $x -= $w[$j];
            if ( $x <= 0 ) { $pick = $list->[$j]; last; }
        }
        my $g = _genresById( $dbh, $pick->[6] );
        @res = (
            $pick->[0], $pick->[1], $pick->[2], $pick->[3],
            join( ';', _dec( @{ $g->{ $pick->[6] } || [] } ) ),
            $pick->[4], $pick->[5]
        );
        1;
    } or $log->error("SugarCube getRatedRandom failed: $@");
    return @res;
}

1;
__END__
