# SugarCube menu under "My Music", for Material, the apps, the web pages and
# the players. Part of the modified version of SugarCube.
# Copyright (C) 2026 Capricorn, GNU General Public License v3.0,
# WITHOUT ANY WARRANTY (full text in README.md).

package Plugins::SugarCube::Menu;

use strict;
use base qw(Slim::Plugin::OPMLBased);

use Slim::Utils::Log;
use Slim::Utils::Prefs;
use URI::Escape qw(uri_escape_utf8);

my $log   = logger('plugin.sugarcube');
my $prefs = preferences('plugin.SugarCube');

use constant LIVEVIEW => 'plugins/SugarCube/settings/liveview.html';

sub init {
    my $class = shift;
    $class->SUPER::initPlugin(
        feed   => \&feed,
        tag    => 'sugarcubemenu',
        node   => 'myMusic',
        menu   => 'browse',
        weight => 95,
    );
}

# this is not a plugin of its own: name and icon come from SugarCube
sub getDisplayName { return 'PLUGIN_SUGARCUBE'; }
sub playerMenu     { return undef; }                # classic players: the menu in Plugin.pm
sub modeName       { return undef; }
sub _pluginDataFor {
    my ( $class, $key ) = @_;
    return undef if $key eq 'id';
    return Plugins::SugarCube::Plugin->_pluginDataFor($key);
}

# Material takes the icon for "My Music" from the entry itself, not from its window
sub initJive {
    my ( $class, %args ) = @_;
    my $menu = $class->SUPER::initJive(%args);
    $_->{'icon-id'} ||= $class->_pluginDataFor('icon') foreach @{ $menu || [] };
    return $menu;
}

# optional row on Material's home screen: what SugarCube has queued lately
sub initHomeExtra {
    return unless Slim::Utils::PluginManager->isEnabled('Plugins::MaterialSkin::Plugin')
      && Plugins::MaterialSkin::Plugin->can('registerHomeExtra');
    eval {
        require Plugins::SugarCube::HomeExtra;
        Plugins::SugarCube::HomeExtra->initPlugin();
        1;
    } or $log->warn("SugarCube: no row on Material's home screen: $@");
}

sub _text { return { type => 'text', name => $_[0] }; }

# a library track that can be played, with its context menu
sub _trackItem {
    my ( $row, $line2 ) = @_;
    my $line1 = $row->{title} . ( defined $row->{artist} && $row->{artist} ne '' ? " - $row->{artist}" : '' );
    $line2 = $row->{album} unless defined $line2 && $line2 ne '';
    my $cover = $row->{cover} ? "music/$row->{cover}/cover" : undef;
    return { type => 'text', name => $line1, line1 => $line1, line2 => $line2, image => $cover }
      unless $row->{id} && defined $row->{url};
    my %cmd = ( command => ['playlistcontrol'], fixedParams => { track_id => $row->{id} } );
    return {
        type        => 'audio',
        name        => $line1,
        line1       => $line1,
        line2       => $line2,
        image       => $cover,
        url         => $row->{url},
        playall     => 0,
        itemActions => {
            info => { command => [ 'trackinfo', 'items' ], fixedParams => { track_id => $row->{id} } },
            play   => { %cmd, fixedParams => { track_id => $row->{id}, cmd => 'load' } },
            add    => { %cmd, fixedParams => { track_id => $row->{id}, cmd => 'add' } },
            insert => { %cmd, fixedParams => { track_id => $row->{id}, cmd => 'insert' } },
        },
    };
}

sub historyItems {
    my $client = shift;
    my @items = map { _trackItem( $_,
            join( ' - ', grep { defined && $_ ne '' } $_->{album}, $_->{note} ) ) }
      Plugins::SugarCube::Breakout::historyRows($client);
    return @items ? @items : _text( $client->string('PLUGIN_SC_HISTORY_EMPTY') );
}

sub feed {
    my ( $client, $cb, $args ) = @_;
    if ( !$client ) {
        $cb->( { items => [ _text( Slim::Utils::Strings::string('PLUGIN_SC_WEB_NOPLAYER') ) ] } );
        return;
    }
    my $s   = sub { $client->string(@_) };
    my $cp  = $prefs->client($client);
    my $cmd = \&Plugins::SugarCube::Plugin::commandItem;
    my $on  = ( $cp->get('sugarcube_status') || 0 ) == 1;
    my ( $current, $next, $replaceable ) = Plugins::SugarCube::Breakout::queueRows($client);
    my @items;

    # Material appends paging numbers to a command, so every command here
    # carries its own argument ("next", "current")
    if ($next) {
        my $item = _trackItem( $next, $s->('PLUGIN_SUGARCUBE_UPNEXT') );
        push @items, $item;
        push @items, $cmd->( $s->('PLUGIN_JIVE_NEXT'), 'refresh', 'sugarcube', 'replace', 'next' )
          if $replaceable;
    }
    my $way = Plugins::SugarCube::Plugin::currentWay($client);
    push @items, {
        type  => 'link',
        name  => $s->('PLUGIN_SC_WAYS') . ( $on ? ' (' . $s->( 'PLUGIN_SC_WAY_' . uc($way) ) . ')' : '' ),
        items => [ map { $cmd->( ( $on && $_ eq $way ? "\x{2713} " : '' ) . $s->( 'PLUGIN_SC_WAY_' . uc($_) ),
                    'nowPlaying', 'sugarcube', 'start', $_ ) } qw(similar anchors moods free) ],
    };
    push @items, $cmd->( $s->('PLUGIN_SC_MIXFROMPLAYING'), 'nowPlaying', 'sugarcube', 'mixfrom', 'current' )
      if $current;
    push @items, $cmd->( $s->('PLUGIN_SUGARCUBE_KICKOFF'), 'nowPlaying',
        'sugarcube', 'setting', 'sugarcube_auto:0' );

    push @items, {
        type => 'link',
        name => $s->('PLUGIN_SUGARCUBEHIS'),
        url  => sub { my ( $c, $done ) = @_; $done->( { items => [ historyItems($c) ] } ); },
    };

    my $active = $cp->get('sugarcube_profile_active') || '';
    my @names  = Plugins::SugarCube::Breakout::profileNames();
    push @items, {
        type  => 'link',
        name  => $s->('PLUGIN_SC_PROFILES') . ( $active ne '' ? " ($active)" : '' ),
        items => [ map { $cmd->( ( $_ eq $active ? "\x{2713} " : '' ) . $_, 'parent',
                    'sugarcube', 'profileapply', $_ ) } @names ],
      } if @names;

    my $A = Plugins::SugarCube::Plugin::referenceUrls($client);
    my @anchors;
    foreach my $k (qw(a b fast slow)) {
        my $K = uc $k;
        push @anchors, _text( $s->( length($k) == 1 ? "PLUGIN_SC_WEB_ANCHOR_$K" : "PLUGIN_SC_MOOD_$K" ) . ': '
              . ( $A->{$k} ne '' ? Plugins::SugarCube::Breakout::trackLabel( $A->{$k} ) : '-' ) );
        push @anchors, $cmd->( $s->("PLUGIN_SC_ANCHOR_${K}_SET"), 'parent',
            'sugarcube', 'anchor', $k, 'current' ) if $current;
        push @anchors, $cmd->( $s->("PLUGIN_SC_ANCHOR_${K}_CLEAR"), 'parent',
            'sugarcube', 'anchor', $k, 'clear' ) if $A->{$k} ne '';
    }
    push @items, { type => 'link', name => $s->('PLUGIN_SC_ANCHORS'), items => \@anchors };

    push @items, $cmd->( $s->( $on ? 'PLUGIN_SUGARCUBE_INJECTOR_OFF' : 'PLUGIN_SUGARCUBE_INJECTOR_ON' ),
        'refresh', 'sugarcube', 'setting', 'sugarcube_status:' . ( $on ? 0 : 1 ) );

    push @items, {
        type    => 'text',
        name    => $s->('PLUGIN_SUGARCUBELV'),
        weblink => '/' . LIVEVIEW . '?player=' . uri_escape_utf8( $client->id ),
    };
    $cb->( { items => \@items } );
}

1;
