#Spicefly - SugarCube - Copyright 2008, 2009, 2010, 2011, 2012, 2013, 2014, 2015, 2016, 2017, 2018, 2019, 2020, 2021 - Charles Parker
#Developed by Charles Parker - https://www.spicefly.com/
#
#Donations are gratefully received to assist with the costs of maintaining spicefly.com and associated knowledge articles
#https://paypal.me/spicefly
#
#
#v6.01 - December 2023
#+===================+
#Licencing Requirements Removed
#Released as Open Source under the GNU General Public License v3.0
#
#In Short Summary
#Complete source code must be made available that includes all changes
#Copyright and license notices must be preserved. 
#Contributors provide an express grant of patent rights.
#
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
#   2026-12  v9.0   (alpha 8.99.x) Smart Pick only; Wobble, TrackStat block,
#                   Vintage, volume/sleep/fade, recipe, artist mix, Google
#                   Traffic removed; block lists; Entdeckungsreise
#                   alpha 2: ratings from LMS only, one request at a time,
#                   replace any waiting track, context menu, menu under My
#                   Music, Live View from the queue, DSTM hook
# Details: CHANGELOG.md. Distributed at https://github.com/Capricorn-lms/sugarcube
# This modified version is released under the GNU General Public License
# v3.0 (full text in README.md), WITHOUT ANY WARRANTY.
# ---------------------------------------------------------------------


package Plugins::SugarCube::Plugin;
use base qw(Slim::Plugin::Base);
use strict;
use Slim::Utils::Misc;
use Slim::Utils::Prefs;
use Slim::Utils::Log;

my $log = Slim::Utils::Log->addLogCategory(
    {
        'category' => 'plugin.sugarcube',

        'defaultLevel' => 'WARN',
        'description'  => getDisplayName(),
    }
);

use Slim::Utils::Strings qw(string);
use Slim::Control::Request;
use Slim::Utils::OSDetect;
use Plugins::SugarCube::Settings;
use Plugins::SugarCube::PlayerSettings;
use Plugins::SugarCube::Breakout;
use Plugins::SugarCube::Menu;
use Plugins::SugarCube::ProtocolHandler;
use Scalar::Util qw(blessed);
use Slim::Utils::Timers;
use Slim::Utils::DateTime;
use JSON::XS::VersionOneAndTwo;
use URI::Escape;
use base qw(Slim::Menu::Base);
my $prefs             = preferences('plugin.SugarCube');
my $htmlTemplate      = 'plugins/SugarCube/settings/history.html';
my $htmlTemplateLV    = 'plugins/SugarCube/settings/liveview.html';
my $htmlQuickPlay     = 'plugins/SugarCube/settings/quickplay.html';
my %nowPlayingmapping = ( 'pause.hold' => 'quietnext', );
my $mixstatus          = ''; # string token if MusicIP failed last time
my %lastGoodSeed       = (); # Smart Pick: last seed path that met the rating floor
my %rhythm             = (); # mood rhythm state per player
my %rhythmTarget       = (); # mood the next track must have (rhythm on)
my %filterCache        = (); # MusicIP filter names, refreshed every 10 min
my %neighbors          = (); # anchor neighbourhoods: "url|filter" -> {time, set}
my %job                = (); # running request per player id: {n, started, playing, pos}
my $jobNo              = 0;
my %backend            = (); # {key, next, composer}, see checkBackend
my %lastQueued         = (); # url SugarCube queued last, per player id
my %prevQueued         = (); # ... and the one before

sub getIcon {
    return Plugins::SugarCube::Plugin->_pluginDataFor('icon');
}
sub getDisplayName { return 'PLUGIN_SUGARCUBE'; }

sub quietnext {
    my $client = shift;
    setUpNext( $client, upNextOn($client) ? 0 : 1 );
}

sub initPlugin {
    my $class  = shift;
    my $client = shift;
    $class->SUPER::initPlugin();
    Slim::Hardware::IR::addModeDefaultMapping( 'playlist',
        \%nowPlayingmapping );
    my $functref = Slim::Buttons::Playlist::getFunctions();
    $functref->{'quietnext'} = \&quietnext;

    Plugins::SugarCube::Settings->new;
    Plugins::SugarCube::PlayerSettings->new;

    Plugins::SugarCube::Breakout::init();
    $log->warn( 'SugarCube ' . Plugins::SugarCube::Breakout::scVersion()
          . ' (Capricorn) started' );

    my $sugarxmas = $prefs->get('sugarxmas');
    if ( $sugarxmas eq '' ) {
        $sugarxmas = 0;
        $prefs->set( 'sugarxmas', "$sugarxmas" );
        $log->debug("SugarCube XMas Block, default to off\n");
    }

    my $sqlitetimeout = $prefs->get('sqlitetimeout');
    if ( $sqlitetimeout eq '' ) {
        $sqlitetimeout = 30;
        $prefs->set( 'sqlitetimeout', "$sqlitetimeout" );
        $log->debug("Sqlitetimeout, default to 30secs\n");
    }

    my $sugarlvweight = $prefs->get('sugarlvweight');
    if ( $sugarlvweight eq '' ) {
        $sugarlvweight = '84';
        $prefs->set( 'sugarlvweight', "$sugarlvweight" );
        $log->debug(
            "SugarCube LV Weighting not Set; $sugarlvweight, default set\n");
    }

    my $sugarhisweight = $prefs->get('sugarhisweight');
    if ( $sugarhisweight eq '' ) {
        $sugarhisweight = '85';
        $prefs->set( 'sugarhisweight', "$sugarhisweight" );
        $log->debug(
            "SugarCube HIS Weighting not Set; $sugarhisweight, default set\n");
    }

    my $sugarport = $prefs->get('sugarport');
    if ( $sugarport eq '' ) {
        $sugarport = '10002';
        $prefs->set( 'sugarport', "$sugarport" );
        $log->debug(
"SugarCube Port not Set; $sugarport for this client, default set to 10002\n"
        );
    }
    my $miphosturl = $prefs->get('miphosturl');
    if ( $miphosturl eq '' ) {
        $miphosturl = 'localhost';
        $prefs->set( 'miphosturl', "$miphosturl" );
        $log->debug(
"SugarCube MIP URL not Set; $miphosturl for this client, default set to localhost\n"
        );
    }
    my $sugarlviconsize = $prefs->get('sugarlviconsize');

    if ( !defined $sugarlviconsize || $sugarlviconsize eq '' ) {
        $sugarlviconsize = '100';
        $prefs->set( 'sugarlviconsize', "$sugarlviconsize" );
        $log->debug(
"SugarCube Album Art not Set; $sugarlviconsize for this client, default set to 100\n"
        );
    }
    my $sugardelay = $prefs->get('sugardelay');
    if ( length($sugardelay) == 1 || length($sugardelay) == 2 ) {
    }
    else {
        $sugardelay = '1';
        $prefs->set( 'sugardelay', "$sugardelay" );
        $log->debug("SugarCube Delay set to 1\n");
    }
    my $sugarmipsize = $prefs->get('sugarmipsize');
    if (   length($sugarmipsize) == 1
        || length($sugarmipsize) == 2
        || length($sugarmipsize) == 3 )
    {
    }
    else {
        $sugarmipsize = '10';
        $prefs->set( 'sugarmipsize', "$sugarmipsize" );
        $log->debug("SugarCube MIPSize set to $sugarmipsize\n");
    }

    my $sugarlvwidth = $prefs->get('sugarlvwidth');
    if ( length($sugarlvwidth) == 2 || length($sugarlvwidth) == 3 ) {
    }
    else {
        $sugarlvwidth = '100';
        $prefs->set( 'sugarlvwidth', "$sugarlvwidth" );
        $log->debug("sugarlvwidth set to 100\n");
    }

    ####
    ####
    ####
    ####

    Slim::Control::Request::subscribe( \&commandCallback,
        [ [ 'play', 'pause', 'stop', 'power', 'playlist' ] ] );
    my $icon = Plugins::SugarCube::Plugin->_pluginDataFor('icon');

    my @menu = (
        {
            text      => Slim::Utils::Strings::string('PLUGIN_SUGARCUBE'),
            id        => 'pluginFoobarActivateSomething',
            'icon-id' => $icon,
            weight    => 20,
            actions   => {
                go => {
                    player => 0,
                    cmd    => [ 'sugarcube', 'menu' ],
                    params => { activate => '1', },
                }
            },
            window => {
                titleStyle => 'settings',
                'icon-id'  => $class->_pluginDataFor('icon')
            },
        },
    );
    Slim::Control::Jive::registerPluginMenu( \@menu, 'settings' );

    Slim::Control::Request::addDispatch( [ 'sugarcube', 'menu' ],
        [ 0, 0, 1, \&jiveSugarCubeMenu ] );
    Slim::Control::Request::addDispatch( [ 'sugarcube', 'setting' ],
        [ 1, 0, 1, \&jiveSugarCubeSetting ] );
    Slim::Control::Request::addDispatch(
        [ 'sugarcube', 'filters', '_filter' ],
        [ 1, 0, 0, \&jive_menu_save_filter ]
    );
    Slim::Control::Request::addDispatch(
        [ 'sugarcube', 'genre', '_genre' ],
        [ 1, 0, 0, \&jive_menu_save_genre ]
    );
    Slim::Control::Request::addDispatch(
        [ 'sugarcube', 'players', '_sendplayer', '_trackid' ],
        [ 1, 0, 0, \&jiveSugarCubeSetting ]
    );
    Slim::Control::Request::addDispatch( [ 'sugarcube', 'profiles' ],
        [ 0, 1, 0, \&cliProfiles ] );
    Slim::Control::Request::addDispatch( [ 'sugarcube', 'profileapply', '_name' ],
        [ 1, 0, 0, \&cliProfileApply ] );
    Slim::Control::Request::addDispatch( [ 'sugarcube', 'profilesave', '_name' ],
        [ 1, 0, 0, \&cliProfileSave ] );
    Slim::Control::Request::addDispatch( [ 'sugarcube', 'profiledelete', '_name' ],
        [ 0, 0, 0, \&cliProfileDelete ] );
    Slim::Control::Request::addDispatch( [ 'sugarcube', 'status' ],
        [ 1, 1, 0, \&cliStatus ] );
    Slim::Control::Request::addDispatch( [ 'sugarcube', 'set', '_key', '_value' ],
        [ 1, 0, 0, \&cliSet ] );
    Slim::Control::Request::addDispatch( [ 'sugarcube', 'profilemenu' ],
        [ 1, 1, 0, \&jiveProfileMenu ] );
    Slim::Control::Request::addDispatch( [ 'sugarcube', 'anchor', '_which', '_value' ],
        [ 1, 0, 0, \&cliAnchor ] );
    Slim::Control::Request::addDispatch( [ 'sugarcube', 'anchorstats', '_cmd' ],
        [ 1, 1, 0, \&cliAnchorStats ] );

    Slim::Control::Request::addDispatch( [ 'sugarcube', 'replace', '_index' ],
        [ 1, 0, 0, \&cliReplace ] );
    Slim::Control::Request::addDispatch( [ 'sugarcube', 'mixfrom', '_trackid' ],
        [ 1, 0, 0, \&cliMixFrom ] );
    Slim::Control::Request::addDispatch( [ 'sugarcube', 'start', '_way' ],
        [ 1, 0, 0, \&cliStart ] );

    Slim::Menu::TrackInfo->registerInfoProvider(
        sugarcubereplace => ( before => 'playitem', func => \&infoReplace ) );
    Slim::Menu::TrackInfo->registerInfoProvider(
        sugarcube => ( after => 'top', func => \&infoMenu ) );

    Plugins::SugarCube::Menu->init();

    Slim::Player::ProtocolHandlers->registerHandler(
        sugarcube => 'Plugins::SugarCube::ProtocolHandler' );

    getAlarmPlaylists();

}

sub postinitPlugin {
    my $class = shift;

    Plugins::SugarCube::Menu->initHomeExtra();
    Slim::Utils::Timers::setTimer( undef, Time::HiRes::time() + 5, \&checkBackend );

    # if user has the Don't Stop The Music plugin enabled, register ourselves
    if (
        Slim::Utils::PluginManager->isEnabled(
            'Slim::Plugin::DontStopTheMusic::Plugin')
      )
    {
        require Slim::Plugin::DontStopTheMusic::Plugin;
        Slim::Plugin::DontStopTheMusic::Plugin->registerHandler(
            'PLUGIN_SUGARCUBE',
            # makes SugarCube selectable; disableDSTM below keeps DSTM from
            # calling it, commandCallback does the work
            sub { kickoff( $_[0] ); }
        );
    }
}

# ---------------------------------------------------------------------
# Context menu of a track ("More"). Replacing sits on the first level, the
# rest in a SugarCube submenu.
# ---------------------------------------------------------------------

# menu entry that runs a command, for Material, the apps, the web pages and
# the classic players
sub commandItem {
    my ( $name, $nextWindow, @cmd ) = @_;
    return {
        type       => 'link',
        name       => $name,
        favorites  => 0,
        nextWindow => $nextWindow,
        url        => sub {
            my ( $client, $cb ) = @_;
            $client->execute( [@cmd] ) if $client;
            $cb->( { items => [ { type => 'text',
                name => $client ? $client->string('PLUGIN_SC_DONE') : 'OK' } ] } );
        },
        jive => { actions => { go => { player => 0, cmd => [@cmd], nextWindow => $nextWindow } } },
    };
}

# "Replace next track" on the playing and the next track, "Replace this
# track" on later ones, nothing elsewhere
sub infoReplace {
    my ( $client, $url, $track, $remoteMeta, $tags ) = @_;
    return unless $client && ref $tags;
    my $i = $tags->{playlistIndex};
    return unless defined $i && $i =~ /^\d+$/;
    my $playing   = Slim::Player::Source::playingSongIndex($client);
    my $streaming = Slim::Player::Source::streamingSongIndex($client) || 0;
    return unless defined $playing && $i >= $playing;
    return if _isStream( _currentUrl($client) );
    my $next = $streaming + 1;
    return if $next >= Slim::Player::Playlist::count($client);
    return commandItem( $client->string('PLUGIN_JIVE_NEXT'), 'parent',
        'sugarcube', 'replace', $next )
      if $i <= $next;
    return commandItem( $client->string('PLUGIN_SC_REPLACE_THIS'), 'parent',
        'sugarcube', 'replace', $i );
}

sub infoMenu {
    my ( $client, $url, $track, $remoteMeta, $tags ) = @_;
    return unless $client;
    my $w = 'grandparent';
    my @items;
    if ( ref $track && !_isStream( $track->url ) ) {
        my $id = $track->id;
        push @items, commandItem( $client->string('PLUGIN_SG_MIXFROMHERE'), 'nowPlaying',
            'sugarcube', 'mixfrom', $id );
        my $A = referenceUrls($client);
        foreach my $k (qw(a b fast slow)) {
            my $set = ( $A->{$k} ne '' && $A->{$k} eq $track->url ) ? 0 : 1;
            push @items, commandItem(
                $client->string( 'PLUGIN_SC_ANCHOR_' . uc($k) . ( $set ? '_THIS' : '_CLEAR' ) ),
                $w, 'sugarcube', 'anchor', $k, $set ? $id : 'clear' );
        }
        push @items, commandItem( $client->string('PLUGIN_SG_PLAYALBUM'), 'nowPlaying',
            'playlistcontrol', 'cmd:load', 'album_id:' . $track->albumid )
          if $track->albumid;
    }
    push @items, commandItem( $client->string(
            $prefs->client($client)->get('sugarcube_mode')
              ? 'PLUGIN_SG_MODE_MIP' : 'PLUGIN_SG_MODE_FREE' ),
        $w, 'sugarcube', 'setting', 'flipmode:0' );
    push @items, commandItem( $client->string(
            ( $prefs->client($client)->get('sugarcube_status') || 0 ) == 1
              ? 'PLUGIN_SUGARCUBE_INJECTOR_OFF' : 'PLUGIN_SUGARCUBE_INJECTOR_ON' ),
        $w, 'sugarcube', 'setting', 'enable_disable:0' );
    push @items, {
        type => 'link',
        name => $client->string('PLUGIN_SG_SENDTOPLAYER'),
        favorites => 0,
        items => [ map {
            commandItem( $_->name, $w, 'sugarcube', 'players', $_->id )
        } grep { $_->id ne $client->id } Slim::Player::Client::clients() ],
      } if Slim::Player::Client::clientCount() > 1;
    return {
        type  => 'link',
        name  => $client->string('PLUGIN_SUGARCUBE'),
        favorites => 0,
        items => \@items,
    };
}

sub jiveSugarCubeMenu {

    no warnings 'numeric';    # stop annoying warnings about numerics

    $log->debug("jiveSugarCubeMenu\n");
    my $request = shift;
    my $client  = $request->client();

    if ( !defined $client ) {
        $request->setStatusNeedsClient();
        return;
    }
    my $sugarcube_style = $prefs->client($client)->get('sugarcube_style');
    my $style_menu;
    if ( $sugarcube_style == 0 || $sugarcube_style < 20 ) { $style_menu = 1; }
    elsif ( $sugarcube_style == 20 || $sugarcube_style < 40 ) {
        $style_menu = 2;
    }
    elsif ( $sugarcube_style == 40 || $sugarcube_style < 60 ) {
        $style_menu = 3;
    }
    elsif ( $sugarcube_style == 60 || $sugarcube_style < 80 ) {
        $style_menu = 4;
    }
    elsif ( $sugarcube_style == 80 || $sugarcube_style < 100 ) {
        $style_menu = 5;
    }
    elsif ( $sugarcube_style == 100 || $sugarcube_style < 120 ) {
        $style_menu = 6;
    }
    elsif ( $sugarcube_style == 120 || $sugarcube_style < 140 ) {
        $style_menu = 7;
    }
    elsif ( $sugarcube_style == 140 || $sugarcube_style < 160 ) {
        $style_menu = 8;
    }
    elsif ( $sugarcube_style == 160 || $sugarcube_style < 180 ) {
        $style_menu = 9;
    }
    elsif ( $sugarcube_style == 180 || $sugarcube_style < 200 ) {
        $style_menu = 10;
    }
    elsif ( $sugarcube_style == 200 ) { $style_menu = 11; }

    my $sugarcube_variety = $prefs->client($client)->get('sugarcube_variety');
    my $variety_menu;
    if    ( $sugarcube_variety == 0 ) { $variety_menu = 1; }
    elsif ( $sugarcube_variety == 1 ) { $variety_menu = 2; }
    elsif ( $sugarcube_variety == 2 ) { $variety_menu = 3; }
    elsif ( $sugarcube_variety == 3 ) { $variety_menu = 4; }
    elsif ( $sugarcube_variety == 4 ) { $variety_menu = 5; }
    elsif ( $sugarcube_variety == 5 ) { $variety_menu = 6; }
    elsif ( $sugarcube_variety == 6 ) { $variety_menu = 7; }
    elsif ( $sugarcube_variety == 7 ) { $variety_menu = 8; }
    elsif ( $sugarcube_variety == 8 ) { $variety_menu = 9; }
    elsif ( $sugarcube_variety == 9 ) { $variety_menu = 10; }

    my @menuItems = (
        {
            text =>
              Slim::Utils::Strings::string('PLUGIN_SUGARCUBE_JIVE_STATUS'),
            choiceStrings => [
                ucfirst( Slim::Utils::Strings::string('OFF') ),
                ucfirst( Slim::Utils::Strings::string('ON') )
            ],
            selectedIndex => $prefs->client($client)->get('sugarcube_status') +
              1,
            actions => {
                do => {
                    choices => [
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_status:0' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_status:1' ],
                        },
                    ]
                },
            },
        },
        {
            text          => Slim::Utils::Strings::string('PLUGIN_JIVE_NEXT'),
            choiceStrings => [ Slim::Utils::Strings::string('PLUGIN_SC_REPLACING') ],
            selectedIndex => 0,
            actions       => {
                do => {
                    choices => [
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_next:0' ],
                        },
                    ]
                },
            },
        },
        {
            text    => Slim::Utils::Strings::string('PLUGIN_SC_ANCHOR_A_SET'),
            actions => { do => { player => 0, cmd => [ 'sugarcube', 'anchor', 'a', 'current' ] } },
        },
        {
            text    => Slim::Utils::Strings::string('PLUGIN_SC_ANCHOR_B_SET'),
            actions => { do => { player => 0, cmd => [ 'sugarcube', 'anchor', 'b', 'current' ] } },
        },
        {
            text    => Slim::Utils::Strings::string('PLUGIN_SC_PROFILES'),
            actions => {
                go => { player => 0, cmd => [ 'sugarcube', 'profilemenu' ] },
            },
        },
        {
            text => Slim::Utils::Strings::string('PLUGIN_SUGARCUBE_KICKOFF'),
            choiceStrings => [ Slim::Utils::Strings::string('PLUGIN_SUGARCUBE_START') ],
            selectedIndex => 0,
            actions       => {
                do => {
                    choices => [
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_auto:0' ],
                        },
                    ]
                },
            },
        },

        {
            text =>
              Slim::Utils::Strings::string('PLUGIN_SUGARCUBE_JIVE_UPNEXT'),
            choiceStrings => [
                ucfirst( Slim::Utils::Strings::string('OFF') ),
                ucfirst( Slim::Utils::Strings::string('ON') )
            ],
            selectedIndex => upNextOn($client) + 1,
            actions => {
                do => {
                    choices => [
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_upnext:0' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_upnext:1' ],
                        },
                    ]
                },
            },
        },
        {
            text =>
              Slim::Utils::Strings::string('PLUGIN_SUGARCUBE_JIVE_MIXTYPE'),
            selectedIndex => $prefs->client($client)->get('sugarcube_mix_type')
              + 1,
            choiceStrings => [ Slim::Utils::Strings::string('PLUGIN_SC_NONE'), Slim::Utils::Strings::string('PLUGIN_SC_FILTER'), Slim::Utils::Strings::string('PLUGIN_SC_GENRE') ],
            actions       => {
                do => {
                    choices => [
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_mixtype:0' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_mixtype:1' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_mixtype:2' ],
                        },
                    ],
                },
            },
        },
        {
            text    => Slim::Utils::Strings::string('PLUGIN_FILTERS'),
            actions => {
                go => {
                    player => 0,
                    cmd =>
                      [ 'sugarcube', 'setting', 'sugarcube_filtertypes:0' ],
                },
            },
        },
        {
            text    => Slim::Utils::Strings::string('PLUGIN_GENRES'),
            actions => {
                go => {
                    player => 0,
                    cmd => [ 'sugarcube', 'setting', 'sugarcube_genretypes:0' ],
                },
            },
        },

        {
            text =>
              Slim::Utils::Strings::string('PLUGIN_SUGARCUBE_JIVE_SONG_ALBUM'),
            selectedIndex =>
              $prefs->client($client)->get('sugarcube_album_song') + 1,
            choiceStrings => [ Slim::Utils::Strings::string('PLUGIN_SC_ALBUM'), Slim::Utils::Strings::string('PLUGIN_SC_SONG') ],
            actions       => {
                do => {
                    choices => [
                        {
                            player => 0,
                            cmd    => [
                                'sugarcube', 'setting',
                                'sugarcube_album_song:0'
                            ],
                        },
                        {
                            player => 0,
                            cmd    => [
                                'sugarcube', 'setting',
                                'sugarcube_album_song:1'
                            ],
                        },
                    ],
                },
            },
        },
        {
            text =>
              Slim::Utils::Strings::string('PLUGIN_SUGARCUBE_JIVE_MIXSTYLE'),
            selectedIndex => $style_menu,
            choiceStrings => [
                "0",   "20",  "40",  "60",  "80", "100",
                "120", "140", "160", "180", "200"
            ],
            actions => {
                do => {
                    choices => [
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_style:0' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_style:20' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_style:40' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_style:60' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_style:80' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_style:100' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_style:120' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_style:140' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_style:160' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_style:180' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_style:200' ],
                        },
                    ],
                },
            },
        },
        {
            text =>
              Slim::Utils::Strings::string('PLUGIN_SUGARCUBE_JIVE_VARIETY'),
            selectedIndex => $variety_menu,
            choiceStrings =>
              [ "0", "1", "2", "3", "4", "5", "6", "7", "8", "9" ],
            actions => {
                do => {
                    choices => [
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_variety:0' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_variety:1' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_variety:2' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_variety:3' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_variety:4' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_variety:5' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_variety:6' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_variety:7' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_variety:8' ],
                        },
                        {
                            player => 0,
                            cmd =>
                              [ 'sugarcube', 'setting', 'sugarcube_variety:9' ],
                        },
                    ],
                },
            },
        },
    );
    my $cnt = 0;
    foreach my $item (@menuItems) {
        $request->setResultLoopHash( 'item_loop', $cnt, $item );
        $cnt++;
    }
    $request->addResult( 'offset', 0 );
    $request->addResult( 'count',  scalar(@menuItems) );
    $request->setStatusDone();
}

sub filter_filter {
    $log->debug("Filter_filter\n");

    my $request   = shift;
    my $client    = $request->client();
    my $l_filters = Plugins::SugarCube::PlayerSettings::getFilterList($client);
    my @listRef   = ();
    foreach my $filter ( sort keys %$l_filters ) {
        push @listRef, $l_filters->{$filter};
    }

    my $activefilter = $prefs->client($client)->get('sugarcube_filteractive');

    my @filtermenu = ();
    my $val;
    foreach my $filter (@listRef) {
        if ( $filter eq $activefilter ) {
            $val = 1;
        }
        else { $val = 0; }
        push @filtermenu,
          {
            id      => $filter,
            text    => $filter,
            radio   => $val,
            actions => {
                do => {
                    player => 0,
                    cmd    => [ 'sugarcube', 'filters', $filter ],
                },
            },
          };
    }

    my $numitems = scalar(@filtermenu);

    $request->addResult( "base", { window => { titleStyle => 'noidea' } } );
    $request->addResult( "count",  $numitems );
    $request->addResult( "offset", 0 );
    my $cnt = 0;
    for my $eachPreset ( @filtermenu[ 0 .. $#filtermenu ] ) {
        $request->setResultLoopHash( 'item_loop', $cnt, $eachPreset );
        $cnt++;
    }

    $request->setStatusDone();

    Slim::Control::Jive::sliceAndShip( $request, $client, \@filtermenu );
}

sub genre_filter {
    $log->debug("Genre_filter\n");

    my $request = shift;
    my $client  = $request->client();

    my $genres  = Plugins::SugarCube::PlayerSettings::getGenresList($client);
    my @listRef = ();
    foreach my $genre ( sort keys %$genres ) {
        push @listRef, $genres->{$genre};
    }

    my $activefilter = $prefs->client($client)->get('sugarcube_genre');

    my @filtermenu = ();
    my $val;
    foreach my $genre (@listRef) {
        if ( $genre eq $activefilter ) {
            $val = 1;
        }
        else { $val = 0; }
        push @filtermenu,
          {
            id      => $genre,
            text    => $genre,
            radio   => $val,
            actions => {
                do => {
                    player => 0,
                    cmd    => [ 'sugarcube', 'genre', $genre ],
                },
            },
          };
    }

    my $numitems = scalar(@filtermenu);

    $request->addResult( "base", { window => { titleStyle => 'noidea' } } );
    $request->addResult( "count",  $numitems );
    $request->addResult( "offset", 0 );
    my $cnt = 0;
    for my $eachPreset ( @filtermenu[ 0 .. $#filtermenu ] ) {
        $request->setResultLoopHash( 'item_loop', $cnt, $eachPreset );
        $cnt++;
    }

    $request->setStatusDone();

    Slim::Control::Jive::sliceAndShip( $request, $client, \@filtermenu );
}

sub playalbum {
    my $client = shift;
    my ($row) = Plugins::SugarCube::Breakout::trackRows( _currentUrl($client) );
    return unless $row && $row->{albumid};
    $client->execute( [ 'playlistcontrol', 'cmd:load', "album_id:$row->{albumid}" ] );
    _popup( $client, $client->string('PLUGIN_SC_ALBUM_QUEUED') );
}

sub flipmixmode {
    my $client = shift;
    my $free   = $prefs->client($client)->get('sugarcube_mode') ? 0 : 1;
    $prefs->client($client)->set( 'sugarcube_mode', $free );
    _popup( $client, $client->string(
        $free ? 'PLUGIN_SC_MODE_FREE_ON' : 'PLUGIN_SC_MODE_MIP_ON' ) );
}

sub sendtoanotherplayer {
    my $request   = shift;
    my $client    = $request->client();
    my $myplayers = Plugins::SugarCube::PlayerSettings::grabPlayers();
    my @listRef   = ();
    foreach my $player ( sort keys %$myplayers ) {
        push @listRef, $myplayers->{$player};
    }

    my @filtermenu = ();
    my $val;
    foreach my $player (@listRef) {
        $val = 0;
        push @filtermenu,
          {
            id      => $player,
            text    => $player,
            radio   => $val,
            actions => {
                do => {
                    player => 0,
                    cmd    => [ 'sugarcube', 'players', $player ],
                },
            },
          };
    }
    my $numitems = scalar(@filtermenu);

    $request->addResult( "base", { window => { titleStyle => 'noidea' } } );
    $request->addResult( "count",  $numitems );
    $request->addResult( "offset", 0 );
    my $cnt = 0;
    for my $eachPreset ( @filtermenu[ 0 .. $#filtermenu ] ) {
        $request->setResultLoopHash( 'item_loop', $cnt, $eachPreset );
        $cnt++;
    }
    $request->setStatusDone();
    Slim::Control::Jive::sliceAndShip( $request, $client, \@filtermenu );
}

sub jive_menu_save_genre {
    my $request = shift;
    my $client  = $request->client();

    $log->debug("jive_menu_save_genre\n");

    if ( !defined $client ) {
        $request->setStatusNeedsClient();
        return;
    }
    if ( defined( $request->getParam('_genre') ) ) {
        $log->debug("Save Genres\n");
        $prefs->client($client)
          ->set( 'sugarcube_genre', $request->getParam('_genre') );
    }
    $request->setStatusDone();
}

sub jive_menu_save_filter {
    my $request = shift;
    my $client  = $request->client();

    #	$log->debug("jive_menu_save_filter\n");

    if ( !defined $client ) {
        $request->setStatusNeedsClient();
        return;
    }
    if ( defined( $request->getParam('_filter') ) ) {
        $log->debug("Param _filter\n");
        $prefs->client($client)
          ->set( 'sugarcube_filteractive', $request->getParam('_filter') );
    }
    $request->setStatusDone();
}

sub jiveSugarCubeSetting {
    no warnings 'numeric';

    my $request = shift;
    my $client  = $request->client();

    #	$log->debug("jiveSugarCubeSetting\n");

    if ( !defined $client ) { $request->setStatusNeedsClient(); return; }

    if ( defined( $request->getParam('sugarcube_next') ) ) {
        SugarCubeReplaceNext($client);
    }
    if ( defined( $request->getParam('playalbum') ) ) {
        playalbum($client);
    }
    if ( defined( $request->getParam('flipmode') ) ) {
        flipmixmode($client);
    }
    if ( defined( $request->getParam('enable_disable') ) ) {
        setStatus( $client, ( $prefs->client($client)->get('sugarcube_status') || 0 ) == 1 ? 0 : 1 );
    }
    if ( defined( $request->getParam('mixfromhere') ) ) {
        mixFrom($client);
    }
    if ( defined( $request->getParam('sendtoplayer') ) ) {
        sendtoanotherplayer($request);
    }

    # goes into a random loop for reasons unknown
    if ( defined( $request->getParam('sugarcube_filtertypes') ) ) {
        filter_filter($request);
    }
    if ( defined( $request->getParam('sugarcube_genretypes') ) ) {
        genre_filter($request);
    }
    if ( defined( $request->getParam('sugarcube_auto') ) ) {
        AutoStartMix($client);
    }

    if ( defined( $request->getParam('_sendplayer') ) ) {
        my $player = Slim::Player::Client::getClient( $request->getParam('_sendplayer') );
        my $id     = $request->getParam('_trackid');
        my $url;
        if ( defined $id && $id =~ /^\d+$/ ) {
            my $track = Slim::Schema->find( 'Track', $id );
            $url = $track->url if $track;
        }
        $url = _currentUrl($client) if !defined $url;
        $player->execute( [ 'playlist', 'loadtracks', 'listRef', [$url] ] )
          if $player && $url ne '';
    }

    if ( defined( $request->getParam('sugarcube_status') ) ) {
        setStatus( $client, $request->getParam('sugarcube_status') == 1 ? 1 : 0 );
    }
    if ( defined( $request->getParam('sugarcube_upnext') ) ) {
        setUpNext( $client, $request->getParam('sugarcube_upnext') == 1 ? 1 : 0 );
    }
    if ( defined( $request->getParam('sugarcube_mixtype') ) ) {
        $prefs->client($client)
          ->set( 'sugarcube_mix_type',
            $request->getParam('sugarcube_mixtype') );
    }
    if ( defined( $request->getParam('sugarcube_album_song') ) ) {
        $prefs->client($client)
          ->set( 'sugarcube_album_song',
            $request->getParam('sugarcube_album_song') );
    }
    if ( defined( $request->getParam('sugarcube_style') ) ) {
        $prefs->client($client)
          ->set( 'sugarcube_style', $request->getParam('sugarcube_style') );
    }
    if ( defined( $request->getParam('sugarcube_variety') ) ) {
        $prefs->client($client)
          ->set( 'sugarcube_variety', $request->getParam('sugarcube_variety') );
    }
    $request->setStatusDone();
}

sub shutdownPlugin {
    Slim::Control::Request::unsubscribe( \&commandCallback );
}

sub SugarCubeReplaceNext { return replaceTrack( $_[0] ); }

# Replace a waiting track (default: the next one) by another one that fits.
# The rejected track is not offered again for the rest of the evening.
sub replaceTrack {
    my ( $client, $index ) = @_;
    my $streaming = Slim::Player::Source::streamingSongIndex($client) || 0;
    my $count     = Slim::Player::Playlist::count($client);
    $index = $streaming + 1 if !defined $index || $index !~ /^\d+$/;

    if ( _isStream( _currentUrl($client) ) ) {
        _popup( $client, $client->string('PLUGIN_SC_REPLACE_STREAM') );
        return 0;
    }
    if ( $index <= $streaming || $index >= $count ) {
        # The player already loads the next track (the last seconds of a
        # track), or nothing is waiting yet.
        my $loading = $streaming > ( Slim::Player::Source::playingSongIndex($client) || 0 );
        _popup( $client, $client->string(
            $loading ? 'PLUGIN_SC_REPLACE_LATE' : 'PLUGIN_SC_REPLACE_NONE' ) );
        kickoff($client) unless $loading;
        return 0;
    }
    my $url = Slim::Player::Playlist::url( $client, $index );
    Plugins::SugarCube::Breakout::reject( $client, $url );

    # a rejected track does not count for the mood rhythm
    my $st = $rhythm{$client};
    if ( $st && ( $lastQueued{ $client->id } || '' ) eq $url ) {
        $st->{count}-- if $st->{count};
        $st->{tracks}{ $st->{phase} }--
          if $st->{phase} && $st->{tracks} && $st->{tracks}{ $st->{phase} };
        foreach my $t ( keys %{ $st->{seed} || {} } ) {
            delete $st->{seed}{$t} if ( $st->{seed}{$t} || '' ) eq $url;
        }
    }
    my $request = $client->execute( [ 'playlist', 'delete', $index ] );
    $request->source('PLUGIN_SUGARCUBE') if $request;
    _popup( $client, $client->string('PLUGIN_SC_REPLACING') );
    kickoff( $client, { pos => $index } );
    return 1;
}

# Start a mix from a track: it plays on (or is started), everything after it
# goes, and SugarCube takes over.
sub mixFrom {
    my ( $client, $track ) = @_;
    my $url = _currentUrl($client);
    if ( ref $track && $track->url ne $url ) { $url = $track->url; }
    else                                     { $track = undef; }
    if ( _isStream($url) ) {
        _popup( $client, $client->string('PLUGIN_SC_REPLACE_STREAM') );
        return 0;
    }
    setStatus( $client, 1 ) unless active($client);
    delete $rhythm{$client}{phase} if $rhythm{$client};
    _popup( $client, $client->string('PLUGIN_SC_MIXSTART') );
    if ($track) {
        $client->execute( [ 'playlistcontrol', 'cmd:load', 'track_id:' . $track->id ] );
        return 1;    # "new song" does the rest
    }
    my $playing = Slim::Player::Source::playingSongIndex($client) || 0;
    for ( my $i = Slim::Player::Playlist::count($client) - 1 ; $i > $playing ; $i-- ) {
        my $request = $client->execute( [ 'playlist', 'delete', $i ] );
        $request->source('PLUGIN_SUGARCUBE') if $request;
    }
    _jobEnd($client);
    kickoff($client);
    return 1;
}

# Does SugarCube look after this player (switched on, or chosen in DSTM)?
sub active {
    my $client = shift;
    return 0 unless $client;
    return 1 if ( $prefs->client($client)->get('sugarcube_status') || 0 ) == 1;
    my $provider = preferences('plugin.dontstopthemusic')->client($client)->get('provider');
    return ( defined $provider && $provider eq 'PLUGIN_SUGARCUBE' ) ? 1 : 0;
}

# Hook for Don't Stop The Music (with canConflictWithDSTM in install.xml): true
# keeps DSTM out while SugarCube is at work. That includes the case that
# SugarCube is the chosen DSTM provider: commandCallback handles it already,
# and a second start from DSTM would queue two tracks.
sub disableDSTM {
    my ( $class, $client ) = @_;
    return 0 unless $client;
    return active( $client->master );
}

sub cliReplace {
    my $request = shift;
    my $ok = replaceTrack( $request->client(), $request->getParam('_index') );
    $request->addResult( 'replaced', $ok );
    $request->setStatusDone();
}

# ---------------------------------------------------------------------
# Start buttons (9.0): four ways to mix, each one click
#   similar - like the playing track, no rhythm
#   anchors - bridges between the two anchor tracks A and B
#   moods   - lively and calm in turn: two example tracks, or the genre tags
#   free    - FreeStyle, without MusicIP
# Phase lengths survive a detour through "similar" or "free".
# ---------------------------------------------------------------------
sub currentWay {
    my $client = shift;
    return 'free' if $prefs->client($client)->get('sugarcube_mode');
    return 'similar' unless rhythmActive($client);
    return Plugins::SugarCube::Breakout::smartPrefs($client)->{sugarcube_rhythm_source} == 1
      ? 'anchors' : 'moods';
}

# returns '' or the string token of what is missing
sub wayMissing {
    my ( $client, $way ) = @_;
    if ( $way eq 'anchors' ) {
        my $A = anchorUrls($client);
        return 'PLUGIN_SC_WAY_NEED_ANCHORS' unless $A->{a} ne '' && $A->{b} ne '';
        return 'PLUGIN_SC_WAY_SAME_ANCHORS' if $A->{a} eq $A->{b};
    }
    if ( $way eq 'moods' ) {
        my $E = exampleUrls($client);
        return 'PLUGIN_SC_WAY_SAME_EXAMPLES' if $E->{a} ne '' && $E->{a} eq $E->{b};
    }
    return 'PLUGIN_SC_WAY_NEED_EXAMPLES'
      if $way eq 'moods' && !moodByExample($client)
      && !Plugins::SugarCube::Breakout::hasMoodTags();
    return '';
}

# "lively and calm" by example (9.0): one lively and one calm track stand for
# the two moods, so no Slow/Fast tags are needed. Once both are chosen they go
# before the tags. The mix itself is the anchor mode around these two tracks.
sub exampleUrls {
    my $client = shift;
    return {
        a => Plugins::SugarCube::Breakout::smartText( $client, 'sugarcube_example_fast' ),
        b => Plugins::SugarCube::Breakout::smartText( $client, 'sugarcube_example_slow' ),
    };
}

sub moodByExample {
    my $E = exampleUrls(shift);
    return ( $E->{a} ne '' && $E->{b} ne '' && $E->{a} ne $E->{b} ) ? 1 : 0;
}

# the two tracks the anchor mode works with right now
sub mixAnchors {
    my $client = shift;
    return Plugins::SugarCube::Breakout::smartPrefs($client)->{sugarcube_rhythm_source} == 1
      ? anchorUrls($client) : exampleUrls($client);
}

# all four reference tracks of a player, by the name used in commands
sub referenceUrls {
    my $client = shift;
    my ( $A, $E ) = ( anchorUrls($client), exampleUrls($client) );
    return { a => $A->{a}, b => $A->{b}, fast => $E->{a}, slow => $E->{b} };
}

sub phaseName {
    my ( $client, $phase ) = @_;
    return '' unless $phase;
    return uc($phase) if currentWay($client) eq 'anchors';
    return string( $phase eq 'a' || $phase eq 'fast' ? 'PLUGIN_SC_MOOD_FAST' : 'PLUGIN_SC_MOOD_SLOW' );
}

sub startWay {
    my ( $client, $way ) = @_;
    return 'PLUGIN_SC_WAY_UNKNOWN' unless $way =~ /^(?:similar|anchors|moods|free)$/;
    my $missing = wayMissing( $client, $way );
    if ( $missing ne '' ) {
        _popup( $client, $client->string($missing) );
        return $missing;
    }
    my $cp = $prefs->client($client);
    my $sp = Plugins::SugarCube::Breakout::smartPrefs($client);
    my ( $m, $n ) = ( $sp->{sugarcube_rhythm_fast}, $sp->{sugarcube_rhythm_slow} );
    $cp->set( 'sugarcube_rhythm_last', "$m,$n" ) if $m > 0 && $n > 0;

    if ( $way eq 'anchors' || $way eq 'moods' ) {
        if ( !( $m > 0 && $n > 0 ) ) {
            ( $m, $n ) = ( $cp->get('sugarcube_rhythm_last') || '' ) =~ /^([1-9]\d*),([1-9]\d*)$/;
            ( $m, $n ) = ( 3, 3 ) unless $m && $n;
            $cp->set( 'sugarcube_rhythm_fast', $m );
            $cp->set( 'sugarcube_rhythm_slow', $n );
        }
        $cp->set( 'sugarcube_rhythm_source', $way eq 'anchors' ? 1 : 0 );
    }
    elsif ( $way eq 'similar' ) {
        $cp->set( $_, 0 ) foreach qw(sugarcube_rhythm_fast sugarcube_rhythm_slow);
    }
    $cp->set( 'sugarcube_mode', $way eq 'free' ? 1 : 0 );
    delete $rhythm{$client};
    $log->info( "SugarCube [" . $client->name() . "]: start '$way'\n" );

    # something from the library is playing: go on from there
    if ( !_isStream( _currentUrl($client) ) ) {
        mixFrom($client);
        return '';
    }
    # an empty queue or a radio station
    setStatus( $client, 1 ) unless active($client);
    if ( anchorMode($client) ) {
        my ($row) = Plugins::SugarCube::Breakout::trackRows( mixAnchors($client)->{a} );
        if ( $row && $row->{id} ) {
            $client->execute( [ 'playlistcontrol', 'cmd:load', "track_id:$row->{id}" ] );
            return '';
        }
    }
    AutoStartMix($client);
    return '';
}

sub cliStart {
    my $request = shift;
    my $way     = lc( $request->getParam('_way') || '' );
    my $error   = startWay( $request->client(), $way );
    if ( $error eq '' ) { $request->addResult( 'started', $way ); }
    else { $request->addResult( 'error', $request->client()->string($error) ); }
    $request->setStatusDone();
}

sub cliMixFrom {
    my $request = shift;
    my $id      = $request->getParam('_trackid');
    my $track   = ( defined $id && $id =~ /^\d+$/ ) ? Slim::Schema->find( 'Track', $id ) : undef;
    $request->addResult( 'started', mixFrom( $request->client(), $track ) );
    $request->setStatusDone();
}

sub setMode {
    no warnings 'numeric';

    my $class  = shift;
    my $client = shift;
    my $method = shift || '';
    my $item;
    if ( $method eq 'pop' ) { Slim::Buttons::Common::popMode($client); return; }
    my $sugarcube_status = $prefs->client($client)->get('sugarcube_status') || 0;
    my $sugarcube_upnext = upNextOn($client);

    my @topMenuItems = ();
    push @topMenuItems, '{PLUGIN_SUGARCUBE_KICKOFF}';

    if ( $sugarcube_status == 1 ) {
        push @topMenuItems, '{PLUGIN_SUGARCUBE_INJECTOR_OFF}';
    }
    if ( $sugarcube_status == 0 ) {
        push @topMenuItems, '{PLUGIN_SUGARCUBE_INJECTOR_ON}';
    }
    push @topMenuItems, '{PLUGIN_JIVE_NEXT}';
    push @topMenuItems, '{PLUGIN_SG_PLAYALBUM}';    #test

    if ( $sugarcube_upnext == 1 ) {
        push @topMenuItems, '{PLUGIN_SUGARCUBE_UPNEXT_OFF}';
    }
    if ( $sugarcube_upnext == 0 ) {
        push @topMenuItems, '{PLUGIN_SUGARCUBE_UPNEXT_ON}';
    }
    push @topMenuItems, '{PLUGIN_FILTERS}';
    push @topMenuItems, '{PLUGIN_GENRES}';

    push @topMenuItems, '{PLUGIN_SC_MENU_MIXTYPE}';

    my %params = (
        header   => '{PLUGIN_SUGARCUBE} {count}',
        listRef  => \@topMenuItems,
        modeName => 'MYSUGARCUBE',
        onRight  => sub {
            ( $client, $item ) = @_;
            enterCategoryItem( $client, $item );
            $client->update();
        },
    );
    if ( $method eq 'push' ) {
        Slim::Buttons::Common::pushModeLeft( $client, 'INPUT.Choice',
            \%params );
    }
    else {
        Slim::Buttons::Common::pushMode( $client, 'INPUT.Choice', \%params );
        $client->update();
    }
}

sub getDisplayText {
    my ( $client, $item ) = @_;
    my $name = '';
    if ($item) {
        $name = $item->{'name'};
    }
    return $name;
}

sub getFunctions {
    return {};
}

sub enterCategoryItem {
    no warnings 'numeric';

    my $client = shift;
    my $item   = shift;
    if ( $item eq '{PLUGIN_SUGARCUBE_KICKOFF}' ) {
        AutoStartMix( $client, $item );
    }
    elsif ( $item eq '{PLUGIN_SUGARCUBE_INJECTOR_ON}' ) {
        ToggleInjector( $client, $item );
    }
    elsif ( $item eq '{PLUGIN_SUGARCUBE_INJECTOR_OFF}' ) {
        ToggleInjector( $client, $item );
    }
    elsif ( $item eq '{PLUGIN_SUGARCUBE_UPNEXT_ON}' ) {
        UpNext( $client, $item );
    }
    elsif ( $item eq '{PLUGIN_SUGARCUBE_UPNEXT_OFF}' ) {
        UpNext( $client, $item );
    }
    elsif ( $item eq '{PLUGIN_JIVE_NEXT}' ) {
        SugarCubeReplaceNext($client);
    }
    elsif ( $item eq '{PLUGIN_SG_PLAYALBUM}' ) {
        playalbum($client);
    }

    elsif ( $item eq '{PLUGIN_FILTERS}' ) {
        my $genres = Plugins::SugarCube::PlayerSettings::getFilterList($client);
        my @listRef = ();
        foreach my $genre ( sort keys %$genres ) {
            push @listRef, $genres->{$genre};
        }
        Slim::Buttons::Common::pushModeLeft(
            $client,
            'INPUT.Choice',
            {
                header         => '{PLUGIN_FILTERS}',
                headerAddCount => 1,
                listRef        => \@listRef,
                modeName       => 'MYSUGARCUBE',
                overlayRef     => sub {
                    my ( $client, $account ) = @_;
                    my $curAccount =
                      $prefs->client($client)->get('sugarcube_filteractive');
                    if ( $account eq $curAccount ) {
                        return [ undef, '[X]' ];
                    }
                    else {
                        return [ undef, '[ ]' ];
                    }
                },
                callback => sub {
                    my ( $client, $exittype ) = @_;
                    $exittype = uc $exittype;
                    if ( $exittype eq 'LEFT' ) {
                        Slim::Buttons::Common::popModeRight($client);
                    }
                    elsif ( $exittype eq 'RIGHT' ) {
                        my $value = $client->modeParam('valueRef');
                        my $curAccount;
                        if ( $$value == 0 ) { $curAccount = "(None)"; }
                        $prefs->client($client)
                          ->set( 'sugarcube_filteractive', "$$value" );
                        $client->update();
                    }
                    else {
                        $client->bumpRight;
                    }
                },
            }
        );
        $client->update();
    }

    elsif ( $item eq '{PLUGIN_GENRES}' ) {
        my $genres = Plugins::SugarCube::PlayerSettings::getGenresList($client);
        my @listRef = ();
        foreach my $genre ( sort keys %$genres ) {
            push @listRef, $genres->{$genre};
        }
        Slim::Buttons::Common::pushModeLeft(
            $client,
            'INPUT.Choice',
            {
                header         => '{PLUGIN_FILTERS}',
                headerAddCount => 1,
                listRef        => \@listRef,
                modeName       => 'MYSUGARCUBE',
                overlayRef     => sub {
                    my ( $client, $account ) = @_;
                    my $curAccount =
                      $prefs->client($client)->get('sugarcube_genre');
                    if ( $account eq $curAccount ) {
                        return [ undef, '[X]' ];
                    }
                    else {
                        return [ undef, '[ ]' ];
                    }
                },
                callback => sub {
                    my ( $client, $exittype ) = @_;
                    $exittype = uc $exittype;
                    if ( $exittype eq 'LEFT' ) {
                        Slim::Buttons::Common::popModeRight($client);
                    }
                    elsif ( $exittype eq 'RIGHT' ) {
                        my $value = $client->modeParam('valueRef');

                        $prefs->client($client)
                          ->set( 'sugarcube_genre', "$$value" );
                        $client->update();

                    }
                    else {
                        $client->bumpRight;
                    }
                },
            }
        );
        $client->update();
    }
    elsif ( $item eq '{PLUGIN_SC_MENU_MIXTYPE}' ) {
        my @listRef = ();
        push @listRef, '{PLUGIN_SC_NONE}';
        push @listRef, '{PLUGIN_SC_MIX_FILTER}';
        push @listRef, '{PLUGIN_SC_MIX_GENRE}';

        Slim::Buttons::Common::pushModeLeft(
            $client,
            'INPUT.Choice',
            {
                header         => '{PLUGIN_SC_MENU_MIXTYPE}',
                headerAddCount => 1,
                listRef        => \@listRef,
                modeName       => 'MYSUGARCUBE',
                overlayRef     => sub {
                    my ( $client, $account ) = @_;

                    my $curAccount =
                      $prefs->client($client)->get('sugarcube_mix_type');

                    if ( $curAccount == 0 ) { $curAccount = '{PLUGIN_SC_NONE}'; }
                    if ( $curAccount == 1 ) { $curAccount = '{PLUGIN_SC_MIX_FILTER}'; }
                    if ( $curAccount == 2 ) { $curAccount = '{PLUGIN_SC_MIX_GENRE}'; }

                    if ( $account eq $curAccount ) {
                        return [ undef, '[X]' ];
                    }
                    else {
                        return [ undef, '[ ]' ];
                    }
                },
                callback => sub {
                    my ( $client, $exittype ) = @_;
                    $exittype = uc $exittype;
                    if ( $exittype eq 'LEFT' ) {
                        Slim::Buttons::Common::popModeRight($client);
                    }
                    elsif ( $exittype eq 'RIGHT' ) {
                        my $value = $client->modeParam('valueRef');
                        my $curAccount;
                        my $savevalue;

                        if ( $$value eq '{PLUGIN_SC_NONE}' )        { $savevalue = 0 }
                        if ( $$value eq '{PLUGIN_SC_MIX_FILTER}' ) { $savevalue = 1 }
                        if ( $$value eq '{PLUGIN_SC_MIX_GENRE}' )  { $savevalue = 2 }

                        $prefs->client($client)
                          ->set( 'sugarcube_mix_type', "$savevalue" );
                        $client->update();
                    }
                    else {
                        $client->bumpRight;
                    }
                },
            }
        );
        $client->update();
    }
}

# Is this playlist entry something SugarCube cannot mix from?
sub _isStream {
    my $url = shift;
    return 1 if !defined $url || $url eq '';
    return 1 if $url !~ /^(?:file|tmp):/i;    # radio, online services, sugarcube:track
    return 1 if $url =~ /\.(?:pls|asx)$/i;
    return Slim::Music::Info::isRemoteURL($url) ? 1 : 0;
}

# URL of the playing track as it is stored in the LMS library
sub _currentUrl {
    my $client = shift;
    my $url = Slim::Player::Playlist::url($client);
    return '' unless defined $url;
    $url =~ s/^tmp:/file:/i;    # tracks outside the library
    return $url;
}

# ---------------------------------------------------------------------
# One job per player (9.0 alpha 2). Several "new song" events, or
# Don't Stop The Music on top of our own handling, used to start several
# MusicIP requests for the same track. A job belongs to the playing track;
# answers of older jobs are dropped.
# ---------------------------------------------------------------------
sub _jobStart {
    my ( $client, $pos ) = @_;
    return $job{ $client->id } =
      { n => ++$jobNo, started => time(), playing => _currentUrl($client), pos => $pos };
}

sub _jobEnd { my $client = shift; return delete $job{ $client->id }; }

sub _jobRunning {    # for the playing track, and not lost
    my $client = shift;
    my $j = $job{ $client->id } or return 0;
    return ( $j->{playing} eq _currentUrl($client) && time() - $j->{started} < 120 ) ? 1 : 0;
}

sub _jobCurrent {    # does this answer belong to the running job?
    my ( $client, $params ) = @_;
    my $j = $job{ $client->id };
    return ( $j && $j->{n} == ( $params->{job} || 0 ) ) ? 1 : 0;
}

# short message on the player
sub _popup {
    my ( $client, $text ) = @_;
    return unless $client;
    my $name = $client->string('PLUGIN_SUGARCUBE');
    $client->showBriefly(
        {
            line => [ $name, $text ],
            jive => { type => 'popupplay', text => [ $name, ' ', $text ] },
        },
        { duration => 5 }
    );
}

# Fires on track change and when timers expire.
# $opt->{pos}: fetch a track for this playlist position (replacing one), also
# if more tracks are waiting.
sub kickoff {
    no warnings 'numeric';

    my ( $client, $opt ) = @_;
    return unless $client;    # Catch when client has disappeared
    my $pos = ref $opt eq 'HASH' ? $opt->{pos} : undef;

    my $song = _currentUrl($client);
    return if _isStream($song);

    Plugins::SugarCube::Breakout::TrackTracker( $client, $song );
    checkBackend();

    # one track ahead: nothing to do unless the last track is playing
    if ( !defined $pos
        && Plugins::SugarCube::Breakout::CheckPosition($client) != 1 )
    {
        $prefs->client($client)->set( 'sugarcube_working', 0 );
        return;
    }
    if ( !defined $pos && _jobRunning($client) ) {
        $log->info("SugarCube: a request for this track is already under way\n");
        return;
    }
    _jobStart( $client, $pos );
    $prefs->client($client)->set( 'sugarcube_working', 1 );

    if ( $prefs->client($client)->get('sugarcube_mode') ) {
        FreeStyle($client);
        return;
    }

    my $plan = rhythmPlan( $client, $song );
    if ($plan) {
        if ( ( $plan->{mode} || '' ) eq 'anchor' ) {
            anchorRequest( $client, $plan->{thread}, $plan->{stage}, 0, {}, $plan->{reseed} );
        }
        else {
            rhythmRequest( $client, $plan->{mood}, $plan->{stage}, 0, {} );
        }
        return;
    }
    delete $rhythmTarget{$client};
    if ( $log->is_info ) {
        my $why = rhythmOffReason($client);
        $log->info( "SugarCube rhythm off for player " . $client->name()
              . ( $why ne '' ? " ($why)" : '' ) . "\n" );
    }

    my $seed = Slim::Utils::Misc::pathFromFileURL($song);
    my $sp   = Plugins::SugarCube::Breakout::smartPrefs($client);
    if ( $sp->{sugarcube_seedguard} == 1 ) {
        # A low-rated current track (e.g. after a fallback or a manual
        # choice) would pull the mix away. Seed from the last track that
        # met the floor instead, if that was within the last 3 hours.
        # MusicIP is not asked whether it knows the track (that brings some
        # MusicIP servers down): if no usable answer comes, smartRandom steps in.
        my $min   = $sp->{sugarcube_minstars};
        my $stars = Plugins::SugarCube::Breakout::getTrackStars($song);
        $stars = $sp->{sugarcube_unratedstars} unless defined $stars;
        if ( $min <= 0 || $stars >= $min ) {
            $lastGoodSeed{$client} = [ $seed, time() ];
        }
        elsif ( $lastGoodSeed{$client}
            && time() - $lastGoodSeed{$client}->[1] < 3 * 3600 )
        {
            $seed = $lastGoodSeed{$client}->[0];
            $log->info("SmartPick seed guard: current track has $stars stars, seeding from $seed\n");
        }
    }
    my $unfiltered =
      ( $prefs->client($client)->get('sugarcube_mix_type') || 0 ) == 0;
    SendtoMIPAsync( $client, buildMIPReq( $client, $seed ) . _prevParam( $client, $seed ),
        { seedUrl => $song, unfiltered => $unfiltered } );
}

# same drops for MusicIP's list and for FreeStyle: hard reasons first, soft
# reasons (recent artist/album) last; each drop only touches rows still OK
sub _dropAll {
    my $client = shift;
    Plugins::SugarCube::Breakout::DropGenreAndXMas($client);
    Plugins::SugarCube::Breakout::DropEmPunk($client);
    Plugins::SugarCube::Breakout::DropQueued($client);
    Plugins::SugarCube::Breakout::DropLowRating($client);
    Plugins::SugarCube::Breakout::DropRecentlyPlayed($client);
    Plugins::SugarCube::Breakout::DropArtists($client);
    Plugins::SugarCube::Breakout::DropAlbums($client);
    Plugins::SugarCube::Breakout::DropQueuedArtistsAlbums($client);
}

# remember artist and album of the playing track (repeat locks)
sub _trackPlaying {
    my $client = shift;
    my $url    = _currentUrl($client);
    return if _isStream($url);
    my ($row) = Plugins::SugarCube::Breakout::trackRows($url);
    if ( !$row ) {
        $log->info("SugarCube: the playing track is not in the LMS library: $url\n");
        return;
    }
    Plugins::SugarCube::Breakout::AlbumArtistTracker( $client,
        defined $row->{album}  ? $row->{album}  : '',
        defined $row->{artist} ? $row->{artist} : '' );
}

sub FreeStyle {
    no warnings 'numeric';
    my $client = shift;

    my $range = $prefs->client($client)->get('sugarcube_year_on_off') || 0;
    my @urls =
        $range == 0 ? Plugins::SugarCube::Breakout::FSgetRealRandomSubset($client)
      : $range == 1 ? Plugins::SugarCube::Breakout::FSgetRealRandomSubsetYearRangeStrict($client)
      :               Plugins::SugarCube::Breakout::FSgetRealRandomSubsetYearRangeAny($client);

    _trackPlaying($client);
    Plugins::SugarCube::Breakout::myworkingset( $client,
        Plugins::SugarCube::Breakout::fetchCandidates( $client, \@urls ) );
    _dropAll($client);

    my ($row) = grep { $_->{status} eq 'OK' }
      @{ Plugins::SugarCube::Breakout::getPool($client) };
    my $url;
    if ($row) {
        $url = $row->{url};
        Plugins::SugarCube::Breakout::SaveHistory( $client, $row, undef, 'FREESTYLE' );
    }
    else { $url = _anyTrack($client); }
    addtrack( $client, $url );
    Plugins::SugarCube::Breakout::playlistcull($client);
}

# rated random track, or any track at all if the settings leave none
sub _anyTrack {
    my ( $client, $genre ) = @_;
    my $url = smartRandom( $client, $genre );
    if ( !defined $url || $url eq '' || $url eq 'FAILED' ) {
        $url = Plugins::SugarCube::Breakout::getRealRandom();
        $log->info( "SmartPick: no rated track found, unrated random: "
              . ( defined $url ? $url : '-' ) . "\n" );
        if ( defined $url ) {
            my ($row) = Plugins::SugarCube::Breakout::trackRows($url);
            Plugins::SugarCube::Breakout::SaveHistory( $client, $row, undef, 'RANDOM' ) if $row;
        }
    }
    return $url;
}
# MusicIP's answer (one path per line) as LMS urls
sub _mipUrls {
    my $content = shift;
    my $dpc = $prefs->get('sugardpc');    # Dynamic Path Conversion
    my @urls;
    foreach my $line ( split( /\r?\n/, defined $content ? $content : '' ) ) {
        next if $line eq '';
        my $enc  = Slim::Utils::Unicode::encodingFromString($line);
        my $path = Slim::Utils::Unicode::utf8decode_guess( $line, $enc );
        if ($dpc) {
            foreach my $n ( '', '_2' ) {
                my $from = $prefs->get("nasconvertpath$n");
                my $to   = $prefs->get("localmediapath$n");
                next unless defined $from && $from ne '';
                $to = '' unless defined $to;
                $path =~ s/\Q$from\E/$to/i;
            }
        }
        push @urls, Plugins::SugarCube::Breakout::urlsForPath($path);
    }
    return @urls;
}

# gotMIP - Receive back list URL data dump and process
###
sub gotMIP {
    no warnings 'numeric';

    my $http    = shift;
    my $params  = $http->params();
    my $client  = $params->{'client'};
    my $creator = $params->{'caller'};
    my $content = $http->content();

    $log->debug("\n#### MusicIP Responded with ####\n$content\n");

    if ( !_jobCurrent( $client, $params ) ) {
        $log->info("SugarCube: late MusicIP answer ignored\n");
        return;
    }
    if ( $content =~ /^\s*API error/i ) {
        gotErrorViaHTTP( $http, $content, 1 );
        return;
    }
    $mixstatus = '';    # Reset MIP Status
    my @urls = _mipUrls($content);

    # anchor neighbourhood answer: store it and continue the rhythm request
    if ( $params->{neighborsFor} ) {
        my %set;
        my $i = 0;
        $set{$_} = $i++ foreach @urls;
        $neighbors{ $params->{neighborsFor} . '|' . ( $params->{neighborsFilter} || '' ) } =
          { time => time(), set => \%set };
        anchorRequest( $client, @{ $params->{cont} } );
        return;
    }

    # the queue moved on while MusicIP was busy (album loaded, track added by hand)
    if (   $creator eq 'Spicefly'
        && !defined $job{ $client->id }{pos}
        && Plugins::SugarCube::Breakout::CheckPosition($client) != 1 )
    {
        $log->info("SugarCube: another track is already waiting, answer ignored\n");
        _jobEnd($client);
        return;
    }

    # alarm and Auto Mix start from an empty playlist
    _trackPlaying($client) if $creator eq 'Spicefly';

    # Metadata incl. rating/playcount/lastplayed, kept in MusicIP order
    my @found = Plugins::SugarCube::Breakout::fetchCandidates( $client, \@urls );
    my $sent = () = $content =~ /^\s*\S/mg;
    $log->info( "SugarCube: MusicIP returned $sent tracks, "
          . ( @found / 11 ) . " of them known to LMS\n" );
    Plugins::SugarCube::Breakout::myworkingset( $client, @found );
    _dropAll($client);

    my $url = smartSelect( $client, $creator, $params );
    return if defined $url && $url eq 'DEFER';    # a follow-up request is under way

    if ( !defined $url || $url eq '' ) {
        $log->warn("SugarCube: no track found to queue\n");
        _jobEnd($client);
        return;
    }
    addtrack( $client, $url );
    _finishStart( $client, $creator );
}

# after the first track of an alarm or an Auto Mix
sub _finishStart {
    my ( $client, $creator ) = @_;
    Plugins::SugarCube::Breakout::playlistcull($client);
    return unless $creator eq 'SpiceflyAlarm' || $creator eq 'SpiceflyAutoMix';
    if ( $creator eq 'SpiceflyAlarm' ) {    # remove the alarm's placeholder
        my $request = $client->execute( [ 'playlist', 'delete', 0 ] );
        $request->source('PLUGIN_SUGARCUBE') if $request;
    }
    my $request = $client->execute( ['play'] );
    $request->source('PLUGIN_SUGARCUBE') if $request;
}

# ---------------------------------------------------------------------
# Smart Pick (2026-12): choose one track from the MusicIP candidates,
# weighting similarity (MusicIP order) and rating. Falls back to a rated,
# genre/mood-matched random track when nothing is eligible.
# ---------------------------------------------------------------------
sub smartSelect {
    my ( $client, $creator, $params ) = @_;
    $params ||= {};
    my $B    = 'Plugins::SugarCube::Breakout';
    my $pool = Plugins::SugarCube::Breakout::getPool($client);
    my $rh   = $params->{rhythm};

    # collect natural Fast/Slow crossovers from unfiltered mixes
    if ( $params->{unfiltered} && $params->{seedUrl} ) {
        Plugins::SugarCube::Breakout::recordBridges( $client, $pool,
            Plugins::SugarCube::Breakout::moodOf(
                [ Plugins::SugarCube::Breakout::getGenres( $params->{seedUrl} ) ]
            ) );
    }
    my ( $row, $label );
    if ( $rh && ( $rh->{mode} || '' ) eq 'anchor' ) {
        my $r = anchorSelect( $client, $rh, $pool );
        return 'DEFER' if !ref $r;
        ( $row, $label ) = ( $r->{row}, $r->{label} );
        $rh = undef;    # the tag-rhythm steps below do not apply
        $pool = [] unless $row;
    }
    elsif ($rh) {
        if ( $rh->{stage} eq 'bridge' ) {
            Plugins::SugarCube::Breakout::recordBridges( $client, $pool,
                Plugins::SugarCube::Breakout::moodOf(
                    [ Plugins::SugarCube::Breakout::getGenres( $rh->{seedUrl} ) ]
                ) );
        }
        # only tracks of the mood the rhythm asks for
        $pool = [
            grep {
                ( Plugins::SugarCube::Breakout::moodOf( $_->{genres} ) || '' )
                  eq $rh->{mood}
            } @$pool
        ];
    }

    $row ||= Plugins::SugarCube::Breakout::smartPick( $client, $pool, 0 )
      || Plugins::SugarCube::Breakout::smartPick( $client, $pool, 1 );

    if ( !$row && $rh ) {
        my @base = Plugins::SugarCube::Breakout::baseGenres(
            [ Plugins::SugarCube::Breakout::getGenres( $rh->{seedUrl} || '' ) ] );
        if ( $rh->{stage} eq 'bridge' ) {
            my $b = Plugins::SugarCube::Breakout::pickBridge( $client,
                $rh->{mood}, \@base );
            if ($b) {
                $row   = $b;
                $label = 'collected bridge';
            }
            else {
                $log->info("SugarCube rhythm: no bridge, continuing the $rh->{mood} thread\n");
                rhythmRequest( $client, $rh->{mood}, 'thread', 0, {} );
                return 'DEFER';
            }
        }
        elsif ( $rh->{tries} < 2 ) {
            $log->info("SugarCube rhythm: nothing eligible, trying another $rh->{mood} seed\n");
            rhythmRequest( $client, $rh->{mood}, 'thread', $rh->{tries} + 1,
                $rh->{tried} );
            return 'DEFER';
        }
    }
    elsif ( $row && $rh && $rh->{stage} eq 'bridge' ) {
        $label = 'natural bridge';
    }

    my $url;
    if ($row) {
        $log->info("SugarCube rhythm: $label -> $row->{title}\n") if $label;
        Plugins::SugarCube::Breakout::SaveHistory( $client, $row,
            $label ? "Rhythm: $label" : undef,
            ( $label || '' ) eq 'collected bridge' ? 'BRIDGE' : backendSource() );
        $url = $row->{url};
    }
    else {
        $log->info( "SmartPick: no eligible MusicIP track out of "
              . scalar(@$pool)
              . " candidates, using rated fallback\n" );
        $url = _anyTrack( $client,
            $creator eq 'Spicefly' ? undef : _startGenre($client) );
    }
    $log->debug( "Asking LMS to Queue Track;\n" . ( defined $url ? $url : '' ) . "\n" );
    return $url;
}

# ---------------------------------------------------------------------
# Mood rhythm (6.12): m Fast tracks, then n Slow tracks, each mood
# continuing its own thread. MusicIP only mixes around a seed that passes
# the filter, so every request uses a seed of the target mood.
# ---------------------------------------------------------------------
# why the rhythm is off for this player ('' = it is on)
sub rhythmOffReason {
    my $client = shift;
    my $sp = Plugins::SugarCube::Breakout::smartPrefs($client);
    return "m=$sp->{sugarcube_rhythm_fast} n=$sp->{sugarcube_rhythm_slow}"
      unless $sp->{sugarcube_rhythm_fast} > 0 && $sp->{sugarcube_rhythm_slow} > 0;
    my $mode = $prefs->client($client)->get('sugarcube_mode');
    return "mix mode $mode" if defined $mode && $mode ne '' && $mode != 0;
    return '';
}

sub rhythmActive {
    my $client = shift;
    my $sp = Plugins::SugarCube::Breakout::smartPrefs($client);
    return 0 unless $sp->{sugarcube_rhythm_fast} > 0 && $sp->{sugarcube_rhythm_slow} > 0;
    my $mode = $prefs->client($client)->get('sugarcube_mode');
    return 0 if defined $mode && $mode ne '' && $mode != 0;
    return 1;
}

sub _phaseLength {
    my ( $sp, $mood ) = @_;
    my $n = $mood eq 'slow' ? $sp->{sugarcube_rhythm_slow} : $sp->{sugarcube_rhythm_fast};
    $n += int( rand(3) ) - 1 if $sp->{sugarcube_rhythm_jitter};
    return $n < 1 ? 1 : $n;
}

# decides the mood of the next track and the kind of request
sub rhythmPlan {
    my ( $client, $curUrl ) = @_;
    return undef unless rhythmActive($client);
    my $sp  = Plugins::SugarCube::Breakout::smartPrefs($client);
    if ( anchorMode($client) ) {
        my $A = mixAnchors($client);
        unless ( $A->{a} && $A->{b} ) {
            $log->warn("SugarCube anchors: anchor A or B not set, rhythm paused\n");
            return undef;
        }
        my $key = "$A->{a}|$A->{b}";
        $rhythm{$client} = { seed => {}, anchors => $key }
          if !$rhythm{$client} || ( $rhythm{$client}{anchors} || '' ) ne $key;
        my $st = $rhythm{$client};
        $st->{current} = $curUrl;
        my %len = ( a => 'fast', b => 'slow' );    # m for A, n for B
        if ( !$st->{phase} ) {
            $st->{phase}  = 'a';
            $st->{count}  = 0;
            $st->{length} = _phaseLength( $sp, $len{a} );
        }
        my $stage = 'thread';
        if ( $st->{count} >= $st->{length} ) {
            $st->{phase}  = $st->{phase} eq 'a' ? 'b' : 'a';
            $st->{count}  = 0;
            $st->{length} = _phaseLength( $sp, $len{ $st->{phase} } );
            $stage        = 'bridge';
        }
        $st->{count}++;
        # every k-th track of a thread (counted across phases) mixes from its anchor
        my $k  = $sp->{sugarcube_anchor_reseed};
        my $tc = ++$st->{tracks}{ $st->{phase} };
        my $reseed = ( $k > 0 && $stage eq 'thread' && $tc % $k == 0 ) ? 1 : 0;
        $rhythmTarget{$client} = _anchorMood( $A->{ $st->{phase} } );
        $log->info( "SugarCube anchors [" . $client->name() . "]: next track thread \U$st->{phase}\E ($st->{count}/$st->{length})"
              . ( $stage eq 'bridge' ? ", switching" : "" ) . "\n" );
        return { mode => 'anchor', thread => $st->{phase}, stage => $stage, reseed => $reseed };
    }
    # neither examples nor tags: mix by similarity instead of at random
    if ( !Plugins::SugarCube::Breakout::hasMoodTags() ) {
        $log->info("SugarCube rhythm: no example tracks and no Slow/Fast tags, mixing by similarity\n");
        return undef;
    }
    # coming from the example tracks: start afresh with the tags
    delete $rhythm{$client} if $rhythm{$client} && $rhythm{$client}{anchors};
    my $st  = $rhythm{$client} ||= { seed => {} };
    my $cur = Plugins::SugarCube::Breakout::moodOf(
        [ Plugins::SugarCube::Breakout::getGenres($curUrl) ] );

    # the playing track continues its mood thread if it meets the star window
    if ($cur) {
        my $stars = Plugins::SugarCube::Breakout::getTrackStars($curUrl);
        my $ok    = 1;
        $ok = 0 if defined $stars && $sp->{sugarcube_minstars} > 0
          && $stars < $sp->{sugarcube_minstars};
        $st->{seed}{$cur} = $curUrl if $ok;
    }
    $st->{current} = $curUrl;

    if ( !$st->{phase} ) {
        $st->{phase}  = $cur || 'fast';
        $st->{count}  = $cur ? 1 : 0;    # the playing track opens the phase
        $st->{length} = _phaseLength( $sp, $st->{phase} );
    }
    my $stage = 'thread';
    if ( $st->{count} >= $st->{length} ) {
        $st->{phase}  = $st->{phase} eq 'fast' ? 'slow' : 'fast';
        $st->{count}  = 0;
        $st->{length} = _phaseLength( $sp, $st->{phase} );
        $stage        = 'bridge';
    }
    $st->{count}++;
    $rhythmTarget{$client} = $st->{phase};
    $log->info( "SugarCube rhythm [" . $client->name() . "]: next track $st->{phase} ($st->{count}/$st->{length})"
          . ( $stage eq 'bridge' ? ", switching" : "" ) . "\n" );
    return { mood => $st->{phase}, stage => $stage };
}

sub mipFilterExists {
    my $name = shift;
    return 0 unless defined $name && $name ne '';
    if ( !$filterCache{time} || time() - $filterCache{time} > 600 ) {
        my $list = eval { Plugins::SugarCube::PlayerSettings::getFilterList() } || {};
        $filterCache{names} = { map { lc($_) => $_ } grep { defined } values %$list };
        $filterCache{time}  = time();
    }
    return $filterCache{names}{ lc($name) } ? 1 : 0;
}

sub rhythmRequest {
    my ( $client, $mood, $stage, $tries, $tried ) = @_;
    $tried ||= {};
    my $st     = $rhythm{$client} ||= { seed => {} };
    my $subset = Plugins::SugarCube::Breakout::smartText( $client, 'sugarcube_rhythm_subset' );
    my $cur    = $st->{current} || Slim::Player::Playlist::url($client);
    my ( $seedUrl, $filter, $size );

    if ( $stage eq 'bridge' ) {
        # unfiltered (or subset-only) mix around the playing track: a track of
        # the other mood in it is a natural crossover
        if ( $subset ne '' && !mipFilterExists($subset) ) {
            return rhythmRequest( $client, $mood, 'thread', 0, {} );
        }
        $seedUrl = $cur;
        $filter  = $subset;
        $size    = 75;
    }
    else {
        $seedUrl = $st->{seed}{$mood}
          if $tries == 0 && $st->{seed}{$mood} && !$tried->{ $st->{seed}{$mood} };
        if ( !$seedUrl ) {
            my @base = Plugins::SugarCube::Breakout::baseGenres(
                [ Plugins::SugarCube::Breakout::getGenres($cur) ] );
            $seedUrl = Plugins::SugarCube::Breakout::findMoodSeed( $client,
                $mood, \@base, $tried );
        }
        if ( !$seedUrl ) {
            $log->info("SugarCube rhythm: no $mood seed found, using rated fallback\n");
            return rhythmFallback($client);
        }
        $tried->{$seedUrl} = 1;
        my $name = ( $subset ne '' ? "$subset " : '' ) . ucfirst($mood);
        if ( mipFilterExists($name) ) {
            $filter = $name;
        }
        else {
            $log->warn("SugarCube rhythm: MusicIP filter '$name' not found, mixing without it\n");
            $filter = '';
        }
    }
    my $path = Slim::Utils::Misc::pathFromFileURL($seedUrl);
    my $url  = buildMIPReq( $client, $path, $filter, $size ) . _prevParam( $client, $path );
    $log->info("SugarCube rhythm: $stage request, seed $path, filter '$filter'\n");
    SendtoMIPAsync( $client, $url,
        { rhythm => { mood => $mood, stage => $stage, tries => $tries,
                      tried => $tried, seedUrl => $seedUrl } } );
}

sub rhythmFallback {
    my $client = shift;
    addtrack( $client, _anyTrack($client) );
}

# ---------------------------------------------------------------------
# Anchor mode (6.13): the rhythm alternates between two threads that start
# at two anchor tracks chosen by the listener. No Slow/Fast tags needed:
# MusicIP's similarity keeps each thread in its character. Guard against
# drift: tracks in the neighbourhood (75 nearest) of the OTHER anchor are
# skipped. A track in the neighbourhood of the target anchor, found in a
# mix around the playing track, is a natural bridge.
# ---------------------------------------------------------------------
sub anchorMode {
    my $client = shift;
    return 0 unless rhythmActive($client);
    return 1 if Plugins::SugarCube::Breakout::smartPrefs($client)->{sugarcube_rhythm_source} == 1;
    return moodByExample($client);
}

sub anchorUrls {
    my $client = shift;
    return {
        a => Plugins::SugarCube::Breakout::smartText( $client, 'sugarcube_anchor_a' ),
        b => Plugins::SugarCube::Breakout::smartText( $client, 'sugarcube_anchor_b' ),
    };
}

sub _subsetFilter {
    my $client = shift;
    my $s = Plugins::SugarCube::Breakout::smartText( $client, 'sugarcube_rhythm_subset' );
    return ( $s ne '' && mipFilterExists($s) ) ? $s : '';
}

sub neighborsOf {
    my ( $url, $filter ) = @_;
    my $n = $neighbors{ $url . '|' . ( $filter || '' ) };
    return undef unless $n && time() - $n->{time} < 6 * 3600;
    return $n->{set};
}

sub _anchorMood {
    my $url = shift;
    return undef unless $url;
    return Plugins::SugarCube::Breakout::moodOf(
        [ Plugins::SugarCube::Breakout::getGenres($url) ] );
}

sub anchorRequest {
    my ( $client, $thread, $stage, $tries, $tried, $reseed ) = @_;
    $tried ||= {};
    my $A      = mixAnchors($client);
    my $filter = _subsetFilter($client);

    # both neighbourhoods first (one request each, cached for 6 hours)
    foreach my $t ( 'a', 'b' ) {
        next if neighborsOf( $A->{$t}, $filter );
        my $url = buildMIPReq( $client, Slim::Utils::Misc::pathFromFileURL( $A->{$t} ),
            $filter, 75 );
        $log->info("SugarCube anchors: fetching neighbourhood of anchor \U$t\E\n");
        SendtoMIPAsync( $client, $url,
            { neighborsFor => $A->{$t}, neighborsFilter => $filter,
              cont => [ $thread, $stage, $tries, $tried, $reseed ] } );
        return;
    }

    my $st  = $rhythm{$client} ||= { seed => {} };
    my $cur = $st->{current} || Slim::Player::Playlist::url($client);
    my ( $seed, $size );
    if ( $stage eq 'bridge' ) {
        $seed = $cur;
        $size = 75;
    }
    elsif ( $tries > 0 || $reseed || !$st->{seed}{$thread} ) {
        # back to the anchor's surroundings: a random track among its 75 nearest
        # (or the anchor itself). Seeds need not be playable, so the anchor's
        # own neighbourhood being used up does not exhaust the thread.
        my $nb   = neighborsOf( $A->{$thread}, $filter ) || {};
        my @pool = grep { !$tried->{$_} } ( $A->{$thread}, keys %$nb );
        $seed = @pool ? $pool[ int( rand(@pool) ) ] : $A->{$thread};
    }
    else {
        $seed = $st->{seed}{$thread};
    }
    $tried->{$seed} = 1;
    my $path = Slim::Utils::Misc::pathFromFileURL($seed);
    my $url  = buildMIPReq( $client, $path, $filter, $size ) . _prevParam( $client, $path );
    $log->info( "SugarCube anchors: thread \U$thread\E, $stage request"
          . ( $reseed ? " (back to the anchor)" : "" ) . "\n" );
    SendtoMIPAsync( $client, $url,
        { rhythm => { mode => 'anchor', thread => $thread, stage => $stage,
                      tries => $tries, tried => $tried, seedUrl => $seed } } );
}

# choose from the MusicIP result for thread X; returns {row,label}, {} (fallback) or 'DEFER'
sub anchorSelect {
    my ( $client, $rh, $pool ) = @_;
    my $sp     = Plugins::SugarCube::Breakout::smartPrefs($client);
    my $A      = mixAnchors($client);
    my $X      = $rh->{thread};
    my $Y      = $X eq 'a' ? 'b' : 'a';
    my $filter = _subsetFilter($client);
    my $own    = neighborsOf( $A->{$X}, $filter ) || {};
    my $oth    = neighborsOf( $A->{$Y}, $filter ) || {};
    my $mX     = _anchorMood( $A->{$X} );
    my $mY     = _anchorMood( $A->{$Y} );
    my $tagGuard = $sp->{sugarcube_anchor_tagguard} && $mX && $mY && $mX ne $mY;

    my ( @p, $guarded );
    foreach my $row (@$pool) {
        my $u = $row->{url};
        if ( $rh->{stage} eq 'bridge' ) {
            next unless exists $own->{$u};    # natural bridge into X
        }
        elsif ( $sp->{sugarcube_anchor_guard} && exists $oth->{$u}
            && !( exists $own->{$u} && $own->{$u} < $oth->{$u} ) )
        {
            $guarded++ if ( $row->{status} || '' ) eq 'OK';
            next;
        }
        if ($tagGuard) {
            my $m = Plugins::SugarCube::Breakout::moodOf( $row->{genres} );
            next if $m && $m ne $mX;
        }
        push @p, $row;
    }
    Plugins::SugarCube::Breakout::anchorStatsAdd( $client, 'guarded', $guarded ) if $guarded;

    my $row = Plugins::SugarCube::Breakout::smartPick( $client, \@p, 0 )
      || Plugins::SugarCube::Breakout::smartPick( $client, \@p, 1 );
    if ($row) {
        $rhythm{$client}{seed}{$X} = $row->{url};
        my $m = Plugins::SugarCube::Breakout::moodOf( $row->{genres} );
        Plugins::SugarCube::Breakout::anchorStatsAdd( $client,
            ( $mX && $m ) ? ( $m eq $mX ? 'match' : 'mismatch' ) : 'untagged' );
        return { row => $row,
                 label => ( $rh->{stage} eq 'bridge' ? 'anchor bridge' : undef ) };
    }
    if ( $rh->{stage} eq 'bridge' ) {
        anchorRequest( $client, $X, 'thread', 0, {} );
        return 'DEFER';
    }
    if ( $rh->{tries} < 3 ) {    # try other seeds near the anchor before the fallback
        anchorRequest( $client, $X, 'thread', $rh->{tries} + 1, $rh->{tried} );
        return 'DEFER';
    }
    return {};
}

sub cliAnchor {
    my $request = shift;
    my $client  = $request->client();
    my $which   = lc( $request->getParam('_which') || '' );
    my $value   = $request->getParam('_value');
    $value = '' unless defined $value;
    my $example = ( $which eq 'fast' || $which eq 'slow' ) ? 1 : 0;
    unless ( $which eq 'a' || $which eq 'b' || $example ) {
        $request->addResult( 'error', 'anchor must be a, b, fast or slow' );
        $request->setStatusDone();
        return;
    }
    my $url;
    if    ( $value eq 'clear' )   { $url = ''; }
    elsif ( $value eq 'current' ) {
        $url = Slim::Player::Playlist::url($client) || '';
        $url =~ s/^tmp:/file:/i;
    }
    elsif ( $value =~ /^\d+$/ ) {
        my $t = Slim::Schema->rs('Track')->find($value);
        $url = $t ? $t->url : '';
    }
    else { $url = $value; }
    if ( $value ne 'clear' && $url eq '' ) {
        $request->addResult( 'error', 'track not found' );
        $request->setStatusDone();
        return;
    }
    Plugins::SugarCube::Breakout::settingSet( $client,
        ( $example ? 'sugarcube_example_' : 'sugarcube_anchor_' ) . $which, $url );
    delete $rhythm{$client};
    my $label = Plugins::SugarCube::Breakout::trackLabel($url);
    $client->showBriefly( { 'jive' => { 'type' => 'popupplay',
        'text' => [ $client->string('PLUGIN_SUGARCUBE'), ' ', ( $example
            ? $client->string( 'PLUGIN_SC_MOOD_' . uc($which) ) . ': ' . ( $label ne '' ? $label : '-' )
            : sprintf( $client->string('PLUGIN_SC_ANCHOR_SETTO'), uc($which), $label ne '' ? $label : '-' ) ) ] } } );
    $request->addResult( 'anchor', $which );
    $request->addResult( 'label',  $label );
    $request->setStatusDone();
}

sub cliAnchorStats {
    my $request = shift;
    Plugins::SugarCube::Breakout::anchorStatsReset( $request->client() )
      if ( $request->getParam('_cmd') || '' ) eq 'reset';
    my $s = Plugins::SugarCube::Breakout::anchorStats( $request->client() );
    $request->addResult( $_, $s->{$_} || 0 ) foreach qw(match mismatch untagged guarded);
    $request->setStatusDone();
}

# ---------------------------------------------------------------------
# CLI for profiles and settings (used by the desktop app and the player menu)
#   sugarcube profiles                      -> profiles_loop
#   <player> sugarcube profileapply <name>
#   <player> sugarcube profilesave <name>
#   sugarcube profiledelete <name>
#   <player> sugarcube status               -> all smart settings + state
#   <player> sugarcube set <key> <value>
# ---------------------------------------------------------------------
sub cliProfiles {
    my $request = shift;
    my $i = 0;
    foreach my $n ( Plugins::SugarCube::Breakout::profileNames() ) {
        $request->addResultLoop( 'profiles_loop', $i++, 'name', $n );
    }
    $request->addResult( 'count', $i );
    $request->setStatusDone();
}

sub cliProfileApply {
    my $request = shift;
    my $client  = $request->client();
    my $name    = $request->getParam('_name');
    if ( Plugins::SugarCube::Breakout::profileApply( $client, $name ) ) {
        delete $rhythm{$client}{phase} if $rhythm{$client};
        $client->showBriefly(
            { 'jive' => { 'type' => 'popupplay',
                    'text' => [ $client->string('PLUGIN_SUGARCUBE'), ' ', $client->string('PLUGIN_SC_PROFILE') . ": $name" ] } } );
        $request->addResult( 'applied', $name );
    }
    else { $request->addResult( 'error', "unknown profile" ); }
    $request->setStatusDone();
}

sub cliProfileSave {
    my $request = shift;
    my $ok = Plugins::SugarCube::Breakout::profileSave( $request->client(),
        $request->getParam('_name') );
    $request->addResult( $ok ? 'saved' : 'error', $request->getParam('_name') );
    $request->setStatusDone();
}

sub cliProfileDelete {
    my $request = shift;
    my $ok = Plugins::SugarCube::Breakout::profileDelete( $request->getParam('_name') );
    $request->addResult( $ok ? 'deleted' : 'error', $request->getParam('_name') );
    $request->setStatusDone();
}

sub cliStatus {
    my $request = shift;
    my $client  = $request->client();
    foreach my $k ( Plugins::SugarCube::Breakout::profileKeys(), 'sugarcube_status' ) {
        my $sp = Plugins::SugarCube::Breakout::smartPrefs($client);
        my $v =
            exists $sp->{$k} ? $sp->{$k}
          : $k eq 'sugarcube_rhythm_subset'
          ? Plugins::SugarCube::Breakout::smartText( $client, $k )
          : $prefs->client($client)->get($k);
        $request->addResult( $k, defined $v ? $v : '' );
    }
    $request->addResult( 'way', currentWay($client) );
    $request->addResult( 'profile_active',
        $prefs->client($client)->get('sugarcube_profile_active') || '' );
    my $A = anchorUrls($client);
    $request->addResult( 'anchor_a_label', Plugins::SugarCube::Breakout::trackLabel( $A->{a} ) );
    $request->addResult( 'anchor_b_label', Plugins::SugarCube::Breakout::trackLabel( $A->{b} ) );
    my $E = exampleUrls($client);
    $request->addResult( 'example_fast_label', Plugins::SugarCube::Breakout::trackLabel( $E->{a} ) );
    $request->addResult( 'example_slow_label', Plugins::SugarCube::Breakout::trackLabel( $E->{b} ) );
    my $as = Plugins::SugarCube::Breakout::anchorStats($client);
    $request->addResult( "anchorstats_$_", $as->{$_} || 0 ) foreach qw(match mismatch untagged guarded);
    my $st = $rhythm{$client} || {};
    $request->addResult( 'rhythm_phase', $st->{phase} || '' );
    $request->addResult( 'rhythm_count', $st->{count} || 0 );
    $request->addResult( 'rhythm_length', $st->{length} || 0 );
    $request->setStatusDone();
}

sub cliSet {
    my $request = shift;
    my $client  = $request->client();
    my ( $k, $v ) = ( $request->getParam('_key'), $request->getParam('_value') );
    if ( Plugins::SugarCube::Breakout::settingSet( $client, $k, $v ) ) {
        delete $rhythm{$client}{phase}
          if $rhythm{$client} && $k =~ /rhythm/;
        $request->addResult( 'set', $k );
    }
    else { $request->addResult( 'error', "not allowed: $k" ); }
    $request->setStatusDone();
}

sub jiveProfileMenu {
    my $request = shift;
    my $client  = $request->client();
    my $active  = $prefs->client($client)->get('sugarcube_profile_active') || '';
    my @items;
    foreach my $n ( Plugins::SugarCube::Breakout::profileNames() ) {
        push @items, {
            id      => $n,
            text    => $n,
            radio   => ( $n eq $active ? 1 : 0 ),
            actions => { do => { player => 0, cmd => [ 'sugarcube', 'profileapply', $n ] } },
        };
    }
    @items = ( { text => $request->string('PLUGIN_SC_NOPROFILES'), style => 'itemNoAction' } ) unless @items;
    my $cnt = 0;
    $request->setResultLoopHash( 'item_loop', $cnt++, $_ ) foreach @items;
    $request->addResult( 'offset', 0 );
    $request->addResult( 'count',  scalar(@items) );
    $request->setStatusDone();
}

# Rated random fallback, tried in this order:
#   same genre AND same mood (Slow/Fast) -> same mood -> same genre -> any
sub smartRandom {
    no warnings 'numeric';
    my ( $client, $forceGenre ) = @_;
    my ( @base, @mood );
    my $target = rhythmActive($client) ? $rhythmTarget{$client} : undef;
    if (   defined $forceGenre
        && $forceGenre ne ''
        && $forceGenre ne '0'
        && $forceGenre ne '(None)' )
    {
        @base = ($forceGenre);
    }
    else {
        my $cur = Slim::Player::Playlist::url($client);
        if ( defined $cur && $cur ne '' && $cur ne 'sugarcube:track' ) {
            $cur =~ s/^tmp:/file:/i;
            my @g = Plugins::SugarCube::Breakout::getGenres($cur);
            @mood = grep { Plugins::SugarCube::Breakout::isMoodGenre($_) } @g;
            @base = grep { !Plugins::SugarCube::Breakout::isMoodGenre($_) } @g;
        }
    }
    @mood = ($target) if $target;

    my @tiers;
    push @tiers, [ 'genre+mood', anyGenres => \@base, allGenres => \@mood ]
      if @base && @mood;
    push @tiers, [ 'mood', allGenres => \@mood ] if @mood;
    push @tiers, [ 'genre', anyGenres => \@base ] if @base;
    push @tiers, ['any'];

    my ( @r, $tier );
    foreach my $t (@tiers) {
        my ( $label, %o ) = @$t;
        @r = Plugins::SugarCube::Breakout::getRatedRandom( $client, %o );
        if ( @r && defined $r[0] && $r[0] ne '' ) { $tier = $label; last; }
    }
    if ( !$tier ) {
        $log->info("SmartPick fallback: no track meets the rating settings\n");
        return 'FAILED';
    }

    my ( $url, $artist, $title, $album, $genre, $art, $full ) = @r;
    $log->info("SmartPick fallback ($tier): $title by $artist\n");
    Plugins::SugarCube::Breakout::SaveHistory( $client,
        { url => $url, artist => $artist, title => $title, album => $album,
          genres => $genre, cover => $art, albumid => $full }, "Fallback: $tier", 'RANDOM' );
    my $cp = $prefs->client($client);
    $cp->set( 'sugarcube_randomstatus',      "$title - $artist" );
    $cp->set( 'sugarcube_randomtrack',       "$title - $artist ($tier)" );
    $cp->set( 'sugarcube_stats_random_time',
        Slim::Utils::DateTime::shortDateF() . ' ' . Slim::Utils::DateTime::timeF() );
    $cp->set( 'sugarcube_randomcount', ( $cp->get('sugarcube_randomcount') || 0 ) + 1 );
    return $url;
}

sub SugarDelay {
    my $client = shift;

    # shuffle is always switched off while SugarCube mixes
    $client->execute( [ "playlist", "shuffle", 0 ] )
      if Slim::Player::Playlist::shuffle($client);

    kickoff($client) unless Slim::Player::Sync::isSlave($client);
}

sub SugarPlayerCheck {
    my $client = shift;
    Slim::Utils::Timers::killTimers( $client, \&SugarPlayerCheck );
    Slim::Utils::Timers::setTimer( $client, Time::HiRes::time() + 20,
        \&SugarPlayerCheck );

    my $url = _currentUrl($client);

    # the alarm's placeholder is still there, but something else can play
    if ( $url =~ m/^sugarcube:track/i ) {
        if ( Slim::Player::Playlist::count($client) == 2 ) {
            my $request = $client->execute( [ 'playlist', 'delete', 0 ] );
            $request->source('PLUGIN_SUGARCUBE') if $request;
            $request = $client->execute( ['play'] );
            $request->source('PLUGIN_SUGARCUBE') if $request;
        }
        return;
    }
    return if _isStream($url);
    return unless $client->power()
      && Slim::Player::Source::playmode($client) eq 'play';

    my $display = $prefs->client($client)->get('sugarcube_display') || 0;
    my @line;
    if ( $display == 1 ) {    # Coming Up Next
        my ( undef, $next ) = Plugins::SugarCube::Breakout::queueRows($client);
        return unless $next;
        @line = (
            $client->string('PLUGIN_SUGARCUBE_UPNEXT') . ': ' . $next->{artist},
            $next->{title}, $next->{album}
        );
    }
    elsif ( $display == 2 ) {    # Technical Information
        my ( $title, $cover, $gain, $albumgain ) =
          Plugins::SugarCube::Breakout::getSongTechnical( $client, $url );
        my $none = $client->string('PLUGIN_SC_NONE');
        $cover = !defined $cover || $cover eq '' || $cover eq '0' ? $none
          : $client->string( $cover =~ /^\d+$/ ? 'PLUGIN_SC_COVER_EMBEDDED' : 'PLUGIN_SC_COVER_FOLDER' );
        foreach ( $gain, $albumgain ) { $_ = $none if !defined $_ || $_ eq ''; }
        @line = ( $title, "Cover: $cover", "Album Gain: $albumgain, Track Gain: $gain" );
    }
    elsif ( $display == 3 ) {    # after a random fallback, once
        my $random = $prefs->client($client)->get('sugarcube_randomstatus');
        return if !defined $random || $random eq '';
        $prefs->client($client)->set( 'sugarcube_randomstatus', '' );
        @line = ( $client->string('PLUGIN_SC_RANDOM_CHOSEN'), $random );
    }
    return unless @line;

    $client->showBriefly(
        {
            line => \@line,
            jive => { type => 'popupplay', text => \@line, duration => 5000 },
        },
        { scroll => 1, firstline => 1, block => 1, duration => 5 }
    );
}

# A file path as MusicIP wants it in a request (converted and escaped)
sub _mipPath {
    my $tracktitle = shift;
    my $sugardpc = $prefs->get('sugardpc');    # Dynamic Path Conversion

    if ( $sugardpc == 1 ) {

        my $nasconvertpath = $prefs->get('nasconvertpath');
        my $localmediapath = $prefs->get('localmediapath');
        $log->debug("localmediapath Change Using;$localmediapath\n");
        $log->debug("nasconvertpath Replace With;$nasconvertpath\n");

        $localmediapath = quotemeta $localmediapath;

        $log->debug("Dynamic Change Using;$localmediapath\n");
        $log->debug("Dynamic Replace With;$nasconvertpath\n");
        $log->debug("Original tracktitle;$tracktitle\n");
        $tracktitle =~ s/$localmediapath/$nasconvertpath/i;
        $log->debug("Converted tracktitle;$tracktitle\n");

        my $nasconvertpath_2 = $prefs->get('nasconvertpath_2');
        my $localmediapath_2 = $prefs->get('localmediapath_2');
        $log->debug("localmediapath_2 Change Using;$localmediapath_2\n");
        $log->debug("nasconvertpath_2 Replace With;$nasconvertpath_2\n");

        $localmediapath_2 = quotemeta $localmediapath_2;

        $log->debug("Dynamic Change Using;$localmediapath_2\n");
        $log->debug("Dynamic Replace With;$nasconvertpath_2\n");
        $log->debug("Original tracktitle;$tracktitle\n");
        $tracktitle =~ s/$localmediapath_2/$nasconvertpath_2/i;
        $log->debug("Converted tracktitle;$tracktitle\n");

        my $findos = index( $tracktitle, "/", 0 );
        if ( $findos != 0 ) {

     # Works with Linux LMS and Wintel MIP
     #			$log->debug("LINUX LMS with Wintel MIP - PreTracktitle;$tracktitle\n");
            $tracktitle = Slim::Utils::Unicode::utf8decode_locale($tracktitle);
            $tracktitle = escape($tracktitle);
            $tracktitle =~ s/%2F/%5C/g;
            $tracktitle =~ s/:/%3A/g;
        }
        else {
            # Wintel LMS and Linux MIP
            $tracktitle =~ s/\\/\//g;

     #			$log->debug("WINTEL LMS with LINUX MIP - PreTracktitle;$tracktitle\n");
        }

    }
    else {
#       $log->debug("\nTrack title before decoding;\n$tracktitle\n");
# Without this LMS explodes for Deadmau5%5C01%20-%20Deadmau5%20%96%20Sofi%20Needs%20A%20Ladder.mp3
# However it enocdes it as 2596 so need to switch it back to 96
        $tracktitle =~ s/�/%96/g;
        $tracktitle = Slim::Utils::Unicode::utf8decode_locale($tracktitle);
        $tracktitle = escape($tracktitle);
        $tracktitle =~ s/%2596/%96/g;

        #      $log->debug("Track title after decoding;$tracktitle\n\n");
    }
    return $tracktitle;
}

# ---------------------------------------------------------------------
# What answers on the MusicIP port: MusicIP itself, or a service that speaks
# its language and more ("Composer")? GET /health tells; only that service
# answers it with JSON. Asked once per address, MusicIP is left alone then.
# ---------------------------------------------------------------------
sub checkBackend {
    my $key = $prefs->get('miphosturl') . ':' . $prefs->get('sugarport');
    return if ( $backend{key} || '' ) eq $key && time() < $backend{next};
    %backend = ( key => $key, next => time() + 60,
        composer => ( $backend{key} || '' ) eq $key ? $backend{composer} : 0 );
    my $done = sub {
        my ( $composer, $wait ) = @_;
        return if $backend{key} ne $key;    # address changed meanwhile
        $log->info("SugarCube: Composer answers at $key\n") if $composer && !$backend{composer};
        $backend{composer} = $composer;
        $backend{next}     = time() + $wait;
    };
    Slim::Networking::SimpleAsyncHTTP->new(
        sub {
            my $data = eval { from_json( shift->content ) };
            $done->( ref $data eq 'HASH' ? ( 1, 600 ) : ( 0, 24 * 3600 ) );
        },
        sub {
            my ( $http, $error, $response ) = @_;
            # still loading, or nobody there: ask again in a minute
            my $final = $response && $response->code != 503;
            $done->( 0, $final ? 24 * 3600 : 60 );
        },
        { timeout => 5 }
    )->get("http://$key/health");
}

sub backendSource { return $backend{composer} ? 'COMPOSER' : 'MUSICIP'; }

# "&prev=PATH": the track the new one will follow, if the mix does not start
# from it anyway (anchors, change of mood, seed guard). The Composer then puts
# the best followers first. MusicIP does not know this and does not get it.
sub _prevParam {
    my ( $client, $seed ) = @_;
    return '' unless $backend{composer};
    my $j   = $job{ $client->id };
    my $url = _currentUrl($client);
    if ( $j && defined $j->{pos} && $j->{pos} > 0 ) {
        $url = Slim::Player::Playlist::url( $client, $j->{pos} - 1 );
        $url =~ s/^tmp:/file:/i if defined $url;
    }
    return '' if _isStream($url);
    my $path = Slim::Utils::Misc::pathFromFileURL($url);
    return '' if !defined $path || $path eq '' || $path eq $seed;
    $log->info("SugarCube: the new track will follow $path\n");
    return '&prev=' . _mipPath($path);
}

sub buildMIPReq {

    #$log->debug("\n#### Building MusicIP Request ####\n" );
    my $client         = shift;
    my $tracktitle     = shift;
    my $filterOverride = shift;    # defined = use this MusicIP filter ('' = none), ignore mix type
    my $sizeOverride   = shift;

    my $sugarport    = $prefs->get('sugarport');
    my $miphosturl   = $prefs->get('miphosturl');
    my $sugarmipsize = $prefs->get('sugarmipsize');

    my $scube_style   = $prefs->client($client)->get('sugarcube_style');
    my $scube_variety = $prefs->client($client)->get('sugarcube_variety');
    if ( !defined $scube_style ) {
        $prefs->client($client)->set( 'sugarcube_style', 20 );

#       $log->debug("No MIP Style Setting - Set for this client, default set to 20.\n" );
    }
    if ( !defined $scube_variety ) {
        $prefs->client($client)->set( 'sugarcube_variety', 0 );

#      $log->debug("No MIP Variety Setting - Set for this client, default set to 0.\n" );
    }
    my $sugarcube_style   = '&style=' . $scube_style;
    my $sugarcube_variety = '&variety=' . $scube_variety;

    my $mypageurl;

    $tracktitle = _mipPath($tracktitle);
    my $sugarcube_style =
      '&style=' . $prefs->client($client)->get('sugarcube_style');
    my $sugarcube_variety =
      '&variety=' . $prefs->client($client)->get('sugarcube_variety');
    my $sugarcube_album_song =
      $prefs->client($client)->get('sugarcube_album_song');
    my $album_or_song;

    if ( $sugarcube_album_song == 0 ) {
        $album_or_song = '&album=';    # album
    }
    else {
        $album_or_song = '&song=';     # song
    }

    $mypageurl =
      (     'http://'
          . $miphosturl . ':'
          . $sugarport
          . '/api/mix?&sizetype=tracks&size='
          . ( $sizeOverride || $sugarmipsize )
          . $album_or_song
          . $tracktitle
          . $sugarcube_style
          . $sugarcube_variety );

    my $sugarcube_mix_type = $prefs->client($client)->get('sugarcube_mix_type');
    if ( defined $filterOverride ) {
        $sugarcube_mix_type = -1;    # skip the mix type branches below
        if ( $filterOverride ne '' ) {
            my $f = $filterOverride;
            my $myos = Slim::Utils::OSDetect::OS();
            $f =
              ( $myos eq 'win' || $myos eq 'mac' )
              ? URI::Escape::uri_escape($f)
              : Slim::Utils::Misc::escape($f);
            $mypageurl = $mypageurl . '&filter=' . $f;
        }
    }
    if ( $sugarcube_mix_type == 2 ) {    # Genre Mixing

        my $sugarcube_genre = $prefs->client($client)->get('sugarcube_genre');
        if ( $sugarcube_genre eq '0' || $sugarcube_genre eq '(None)' ) {
            $log->debug("Genre Filter is not set\n");
        }
        else {
            $log->debug("Genre Mixing Using:$sugarcube_genre\n");
            $mypageurl = $mypageurl . '&filter=' . $sugarcube_genre;
        }
    }
    elsif ( $sugarcube_mix_type == 1 ) {    # Filter Mixing

        my $sugarcube_activefilter =
          $prefs->client($client)->get('sugarcube_filteractive');

        if ( $sugarcube_activefilter eq '0' ) {
            $log->debug("Filter Mixing but filter is set to NONE\n");
        }
        else {
            my $myos = Slim::Utils::OSDetect::OS();
            if ( $myos eq 'win' || $myos eq 'mac' ) {
                $sugarcube_activefilter =
                  URI::Escape::uri_escape($sugarcube_activefilter);
            }
            else {
                $sugarcube_activefilter =
                  Slim::Utils::Misc::escape($sugarcube_activefilter);
            }
            $mypageurl = $mypageurl . '&filter=' . $sugarcube_activefilter;
        }
    }
    my $sugarcube_restrict_genre =
      $prefs->client($client)->get('sugarcube_restrict_genre');
    if ( $sugarcube_restrict_genre == 1 ) {
        $mypageurl = $mypageurl . '&mixgenre=1';
    }

# Use to generate a MIP Error for testing
#		$mypageurl = 'http://localhost:10002/api/mix?&sizetype=tracks&size=15&genre=a';
#
#		$log->debug("\nURL to Request:\n$mypageurl\n");
    return $mypageurl;
}


# MusicIP did not answer ($response empty) or refused the request
sub gotErrorViaHTTP {
    my ( $http, $error, $response ) = @_;
    my $params = $http->params();
    my $client = $params->{'client'};
    return unless _jobCurrent( $client, $params );

    if ( !$response ) {
        # Server gone or hanging: another seed would only cost another
        # timeout, so go straight to the rated random track.
        $log->warn( "SugarCube: no answer from MusicIP ("
              . ( defined $error ? $error : '?' ) . "), using a rated random track\n" );
        gotErrorContinue( $client, $params, 'PLUGIN_SC_MIP_NOANSWER' );
        return;
    }
    if ( $params->{neighborsFor} ) {    # refused anchor: continue without guard
        $neighbors{ $params->{neighborsFor} . '|' . ( $params->{neighborsFilter} || '' ) } =
          { time => time(), set => {} };
        anchorRequest( $client, @{ $params->{cont} } );
        return;
    }
    my $rh = $params->{'rhythm'};
    if ( $rh && ( $rh->{mode} || '' ) eq 'anchor' && $rh->{tries} < 3 ) {
        anchorRequest( $client, $rh->{thread}, 'thread', $rh->{tries} + 1, $rh->{tried} );
        return;
    }
    if ( $rh && !$rh->{mode} && $rh->{tries} < 2 ) {
        $log->info("SugarCube rhythm: MusicIP refused seed, trying another\n");
        rhythmRequest( $client, $rh->{mood}, 'thread',
            $rh->{stage} eq 'bridge' ? 0 : $rh->{tries} + 1, $rh->{tried} );
        return;
    }
    $log->info("SugarCube: MusicIP refused the request, using a rated random track\n");
    gotErrorContinue( $client, $params, 'PLUGIN_SC_MIP_REFUSED' );
}

# keep the music playing without MusicIP
sub gotErrorContinue {
    my ( $client, $params, $why ) = @_;
    my $creator = $params->{'caller'};
    $mixstatus = $why;
    _popup( $client, $client->string($why) );

    if (   $creator eq 'Spicefly'
        && !defined $job{ $client->id }{pos}
        && Plugins::SugarCube::Breakout::CheckPosition($client) != 1 )
    {
        _jobEnd($client);
        return;
    }
    my $genre = $creator eq 'Spicefly' ? undef : _startGenre($client);
    addtrack( $client, _anyTrack( $client, $genre ) );
    _finishStart( $client, $creator );
}

# genre for the start of an alarm or an Auto Mix, if one is set
sub _startGenre {
    my $client = shift;
    my $cp = $prefs->client($client);
    return undef unless $cp->get('sugarcube_alarm_type');
    return $cp->get('scalarm_genre');
}


# Set up Async HTTP request
sub SendtoMIPAsync {
    my $client    = shift;
    my $mypageurl = shift;
    my $extra     = shift || {};
    my $j         = $job{ $client->id } || _jobStart($client);
    $j->{started} = time();
    my $http = Slim::Networking::SimpleAsyncHTTP->new(
        \&gotMIP,
        \&gotErrorViaHTTP,
        {
            caller     => 'Spicefly',
            callerProc => \&SendtoMIPAsync,
            client     => $client,
            timeout    => 60,
            job        => $j->{n},
            %$extra
        }
    );
    $log->debug("\n#### Built URL Request for MusicIP:\n $mypageurl\n####\n");
    $http->get($mypageurl);
}

# Add a track (url) at the end of the queue, or where one was replaced
sub addtrack {
    my ( $client, $url ) = @_;
    my $j = _jobEnd($client);
    return if !defined $url || $url eq '';

    my $cp = $prefs->client($client);
    $cp->set( 'sugarcube_trackcount', ( $cp->get('sugarcube_trackcount') || 0 ) + 1 );
    $prevQueued{ $client->id } = $lastQueued{ $client->id };
    $lastQueued{ $client->id } = $url;

    my $request = $client->execute( [ 'playlist', 'addtracks', 'listRef', [$url] ] );
    $request->source('PLUGIN_SUGARCUBE') if $request;

    my $last = Slim::Player::Playlist::count($client) - 1;
    my $streaming = Slim::Player::Source::streamingSongIndex($client) || 0;
    if ( $j && defined $j->{pos} && $j->{pos} < $last && $j->{pos} > $streaming ) {
        $request = $client->execute( [ 'playlist', 'move', $last, $j->{pos} ] );
        $request->source('PLUGIN_SUGARCUBE') if $request;
    }
}

*escape =
  main::ISWINDOWS ? \&URI::Escape::uri_escape : \&URI::Escape::uri_escape_utf8;

sub commandCallback {
    my $request = shift;
    my $client  = $request->client();
    return unless $client;    # Catch when client has disappeared
    my $checklive = $prefs->client($client)->get('sugarcube_status');
    if ( !defined $checklive ) {
        $prefs->client($client)->set( 'sugarcube_status', 0 );
        $log->debug(
            "SugarCube Prefs Not Set for this client, default to Disabled.\n");
    }

    if ( $checklive == 0 ) {    # Disabled if DISABLED and NOT called by DTSM

        my $DTSM_prefs = preferences('plugin.dontstopthemusic');
        my $provider = $DTSM_prefs->client($client)->get('provider') || '';

        if ( $provider eq 'PLUGIN_SUGARCUBE' ) {
            $log->debug("SugarCube is set to DISABLED for this client\n");
            $log->debug(
                "But SugarCube is ACTIVE DTSM Provider so continue...\n");
        }
        else { return; }
    }

    if (   $request->source && ( $request->source eq 'PLUGIN_SUGARCUBE' )
        || ( $request->source && $request->source eq 'ALARM' ) )
    {
        return 1;
    }

    if ( $request->isCommand( [ ['play'] ] ) ) {
        Slim::Utils::Timers::setTimer( $client, Time::HiRes::time() + 10,
            \&SugarPlayerCheck );


        #		$log->debug("SugarCube Timer Set\n");

    }

    if ( $request->isCommand( [ ['playlist'], ['clear'] ] ) ) {
        if ( $rhythm{$client} ) { delete $rhythm{$client}{phase}; }
        _jobEnd($client);
    }

    if ( $request->isCommand( [ ['playlist'], ['newsong'] ] ) ) {
        my $sugardelay = $prefs->get('sugardelay');
        if ( length($sugardelay) == 1 || length($sugardelay) == 2 ) {

            #			$log->debug("SugarCube Delay OK\n");
        }
        else { $sugardelay = 1; }
        Slim::Utils::Timers::killTimers( $client, \&SugarDelay );
        Slim::Utils::Timers::setTimer( $client,
            Time::HiRes::time() + $sugardelay,
            \&SugarDelay );
        Slim::Utils::Timers::setTimer( $client, Time::HiRes::time() + 15,
            \&SugarPlayerCheck );

    }
}

sub dirtyencoder {
    my $mytitle = shift;

    #$log->debug("Pre-Conversion; $mytitle\n");
    $mytitle =~ s/%/%25/g;
    $mytitle =~ s/\^/%5E/g;
    $mytitle =~ s/{/%7B/g;
    $mytitle =~ s/}/%7D/g;
    $mytitle =~ s/�/%80/g;
    $mytitle =~ s/�/%82/g;
    $mytitle =~ s/�/%83/g;
    $mytitle =~ s/�/%84/g;
    $mytitle =~ s/�/%85/g;
    $mytitle =~ s/�/%86/g;
    $mytitle =~ s/�/%87/g;
    $mytitle =~ s/�/%88/g;
    $mytitle =~ s/�/%89/g;
    $mytitle =~ s/�/%8A/g;
    $mytitle =~ s/�/%8B/g;
    $mytitle =~ s/�/%8C/g;
    $mytitle =~ s/�/%91/g;
    $mytitle =~ s/�/%92/g;
    $mytitle =~ s/�/%93/g;
    $mytitle =~ s/�/%94/g;
    $mytitle =~ s/�/%95/g;
    $mytitle =~ s/�/%96/g;
    $mytitle =~ s/�/%97/g;
    $mytitle =~ s/�/%98/g;
    $mytitle =~ s/�/%99/g;
    $mytitle =~ s/�/%9A/g;
    $mytitle =~ s/�/%9B/g;
    $mytitle =~ s/�/%9C/g;
    $mytitle =~ s/�/%9E/g;
    $mytitle =~ s/�/%9F/g;
    $mytitle =~ s/�/%A1/g;
    $mytitle =~ s/�/%A2/g;
    $mytitle =~ s/�/%A3/g;
    $mytitle =~ s/�/%A5/g;
    $mytitle =~ s/�/%A7/g;
    $mytitle =~ s/�/%A8/g;
    $mytitle =~ s/�/%A9/g;
    $mytitle =~ s/�/%AA/g;
    $mytitle =~ s/�/%AB/g;
    $mytitle =~ s/�/%AC/g;
    $mytitle =~ s/�/%AE/g;
    $mytitle =~ s/�/%AF/g;
    $mytitle =~ s/�/%B0/g;
    $mytitle =~ s/�/%B1/g;
    $mytitle =~ s/�/%B2/g;
    $mytitle =~ s/�/%B3/g;
    $mytitle =~ s/�/%B4/g;
    $mytitle =~ s/�/%B5/g;
    $mytitle =~ s/�/%B6/g;
    $mytitle =~ s/�/%B7/g;
    $mytitle =~ s/�/%B8/g;
    $mytitle =~ s/�/%B9/g;
    $mytitle =~ s/�/%BA/g;
    $mytitle =~ s/�/%BB/g;
    $mytitle =~ s/�/%BC/g;
    $mytitle =~ s/�/%BD/g;
    $mytitle =~ s/�/%BE/g;
    $mytitle =~ s/�/%BF/g;
    $mytitle =~ s/�/%C0/g;
    $mytitle =~ s/�/%C1/g;
    $mytitle =~ s/�/%C2/g;
    $mytitle =~ s/�/%C3/g;
    $mytitle =~ s/�/%C4/g;
    $mytitle =~ s/�/%C5/g;
    $mytitle =~ s/�/%C6/g;
    $mytitle =~ s/�/%C7/g;
    $mytitle =~ s/�/%C8/g;
    $mytitle =~ s/�/%C9/g;
    $mytitle =~ s/�/%CA/g;
    $mytitle =~ s/�/%CB/g;
    $mytitle =~ s/�/%CC/g;
    $mytitle =~ s/�/%CD/g;
    $mytitle =~ s/�/%CE/g;
    $mytitle =~ s/�/%CF/g;
    $mytitle =~ s/�/%D0/g;
    $mytitle =~ s/�/%D1/g;
    $mytitle =~ s/�/%D2/g;
    $mytitle =~ s/�/%D3/g;
    $mytitle =~ s/�/%D4/g;
    $mytitle =~ s/�/%D5/g;
    $mytitle =~ s/�/%D6/g;
    $mytitle =~ s/�/%D7/g;
    $mytitle =~ s/�/%D8/g;
    $mytitle =~ s/�/%D9/g;
    $mytitle =~ s/�/%DA/g;
    $mytitle =~ s/�/%DB/g;
    $mytitle =~ s/�/%DC/g;
    $mytitle =~ s/�/%DD/g;
    $mytitle =~ s/�/%DE/g;
    $mytitle =~ s/�/%DF/g;
    $mytitle =~ s/�/%E0/g;
    $mytitle =~ s/�/%E1/g;
    $mytitle =~ s/�/%E2/g;
    $mytitle =~ s/�/%E3/g;
    $mytitle =~ s/�/%E4/g;
    $mytitle =~ s/�/%E5/g;
    $mytitle =~ s/�/%E6/g;
    $mytitle =~ s/�/%E7/g;
    $mytitle =~ s/�/%E8/g;
    $mytitle =~ s/�/%E9/g;
    $mytitle =~ s/�/%EA/g;
    $mytitle =~ s/�/%EB/g;
    $mytitle =~ s/�/%EC/g;
    $mytitle =~ s/�/%ED/g;
    $mytitle =~ s/�/%EE/g;
    $mytitle =~ s/�/%EF/g;
    $mytitle =~ s/�/%F0/g;
    $mytitle =~ s/�/%F1/g;
    $mytitle =~ s/�/%F2/g;
    $mytitle =~ s/�/%F3/g;
    $mytitle =~ s/�/%F4/g;
    $mytitle =~ s/�/%F5/g;
    $mytitle =~ s/�/%F6/g;
    $mytitle =~ s/�/%F7/g;
    $mytitle =~ s/�/%F8/g;
    $mytitle =~ s/�/%F9/g;
    $mytitle =~ s/�/%FA/g;
    $mytitle =~ s/�/%FB/g;
    $mytitle =~ s/�/%FC/g;
    $mytitle =~ s/�/%FD/g;
    $mytitle =~ s/�/%FE/g;
    $mytitle =~ s/�/%FF/g;
    $mytitle =~ s/'/%27/g;
    $mytitle =~ s/\#/%23/g;
    $mytitle =~ s/;/%3B/g;
    $mytitle =~ s/\\/\//g;
    $mytitle =~ s/ /%20/g;
    $mytitle =~ s/`/%60/g;
    $mytitle =~ s/\?/%BF/g;
    $mytitle =~ s/�/%A9/g;
    $mytitle =~ s/\xa0/%A0/g;

    #$log->debug("Post Conversion but Pre-Encoded Path; $mytitle\n");
    my $a = substr( $mytitle, 0, 4 );
    if   ( $a =~ m/:/i ) { $mytitle = 'file:///' . $mytitle; }
    else                 { $mytitle = 'file://' . $mytitle; }

    #$log->debug("Post-Encoded Path; $mytitle\n");
    return $mytitle;
}

sub ToggleInjector {
    my ( $client, $item ) = @_;
    setStatus( $client, $item eq '{PLUGIN_SUGARCUBE_INJECTOR_ON}' ? 1 : 0 );
}

# SugarCube on/off for a player, from every menu
sub setStatus {
    my ( $client, $on ) = @_;
    $prefs->client($client)->set( 'sugarcube_status', $on ? 1 : 0 );
    if   ($on) { SugarCubeEnabled($client); }
    else       { SugarCubeDisabled($client); }
    _popup( $client, $client->string(
        $on ? 'PLUGIN_INJECTORON_MENU_ENABLE' : 'PLUGIN_INJECTOROFF_MENU_DISABLED' ) );
}

sub UpNext {
    my ( $client, $item ) = @_;
    setUpNext( $client, $item eq '{PLUGIN_SUGARCUBE_UPNEXT_ON}' ? 1 : 0 );
}

# "Coming Up Next" is one of the display options of the player settings
sub upNextOn {
    my $client = shift;
    return ( $prefs->client($client)->get('sugarcube_display') || 0 ) == 1 ? 1 : 0;
}

sub setUpNext {
    my ( $client, $on ) = @_;
    $prefs->client($client)->set( 'sugarcube_display', $on ? 1 : 0 );
    _popup( $client, $client->string(
        $on ? 'PLUGIN_UPNEXT_MENU_ENABLE' : 'PLUGIN_UPNEXT_MENU_DISABLED' ) );
}

# MusicIP request for the start of an alarm or an Auto Mix (filter or genre)
sub _startRequest {
    my ( $client, $caller ) = @_;
    my $cp     = $prefs->client($client);
    my $filter = $cp->get(
        $cp->get('sugarcube_alarm_type') ? 'scalarm_genre' : 'scalarm_filter' );
    my $url =
        'http://' . $prefs->get('miphosturl') . ':' . $prefs->get('sugarport')
      . '/api/mix?&sizetype=tracks&size=' . $prefs->get('sugarmipsize');
    if ( defined $filter && $filter ne '' && $filter ne '0' && $filter ne '(None)' ) {
        $url .= '&filter='
          . ( Slim::Utils::OSDetect::OS() =~ /^(?:win|mac)$/
            ? URI::Escape::uri_escape_utf8($filter)
            : Slim::Utils::Misc::escape($filter) );
    }
    _jobStart($client);
    SendtoMIPAsync( $client, $url, { caller => $caller } );
}

sub AutoStartMix {
    my $client = shift;
    _popup( $client, $client->string('PLUGIN_SUGARCUBE_START') );
    my $request = $client->execute( [ 'playlist', 'clear' ] );
    $request->source('PLUGIN_SUGARCUBE') if $request;
    delete $rhythm{$client}{phase} if $rhythm{$client};
    _startRequest( $client, 'SpiceflyAutoMix' );
}

sub SugarCubeEnabled {
    my $client = shift;
    {    # 9.0: always
        my $aprefs = preferences('server');
        $aprefs->client($client)->set( 'playtrackalbum', 0 );
    }
}

sub SugarCubeDisabled {
    my $client = shift;
    {    # 9.0: always
        my $aprefs = preferences('server');
        $aprefs->client($client)->set( 'playtrackalbum', 1 );
    }
}

sub getAlarmPlaylists {
    my $class = shift;
    Slim::Utils::Alarm->addPlaylists(
        'PLUGIN_SUGARCUBE',
        [
            {
                title => '{PLUGIN_SUGARCUBE_TRACK}',
                url   => 'sugarcube:track'
            },
        ]
    );
}

sub AlarmFired {
    my $client = shift;
    _startRequest( $client, 'SpiceflyAlarm' );
}

sub webPages {
    my $class   = shift;
    my $urlBase = 'plugins/SugarCube/settings';

    my $sugarlvweight = $prefs->get('sugarlvweight');
    if (   length($sugarlvweight) == 1
        || length($sugarlvweight) == 2
        || length($sugarlvweight) == 3 )
    {
    }
    else {
        $sugarlvweight = 84;
    }
    my $sugarhisweight = $prefs->get('sugarhisweight');
    if (   length($sugarhisweight) == 1
        || length($sugarhisweight) == 2
        || length($sugarhisweight) == 3 )
    {
    }
    else {
        $sugarhisweight = 85;
    }

    Slim::Web::Pages->addPageLinks( "browseiPeng",
        { 'PLUGIN_SUGARCUBELV' => $htmlTemplateLV } );    #fuck knows
    Slim::Web::Pages->addPageLinks( "browseiPeng",
        { 'PLUGIN_SUGARCUBEHIS' => $htmlTemplate } );
    Slim::Web::Pages->addPageLinks( "browseiPeng",
        { 'PLUGIN_SUGARCUBEQP' => $htmlQuickPlay } );

    Slim::Web::Pages->addPageLinks( "browse",
        { 'PLUGIN_SUGARCUBELV' => $htmlTemplateLV } );
    Slim::Web::Pages->addPageLinks(
        "icons",
        {
            'PLUGIN_SUGARCUBELV' =>
              'plugins/SugarCube/html/images/sugarcube_svg.png'
        }
    );
    Slim::Web::Pages->addPageFunction( "$urlBase/liveview.html",
        \&handleWebList );
    Slim::Web::HTTP::CSRF->protectURI("$urlBase/liveview.html");

    Slim::Web::Pages->addPageLinks( "browse",
        { 'PLUGIN_SUGARCUBEHIS' => $htmlTemplate } );
    Slim::Web::Pages->addPageLinks(
        "icons",
        {
            'PLUGIN_SUGARCUBEHIS' =>
              'plugins/SugarCube/html/images/sugarcube_svg.png'
        }
    );
    Slim::Web::Pages->addPageFunction( "$urlBase/history.html",
        \&handleWebListHistory );
    Slim::Web::HTTP::CSRF->protectURI("$urlBase/history.html");

    Slim::Web::Pages->addPageLinks( "browse",
        { 'PLUGIN_SUGARCUBEQP' => $htmlQuickPlay } );
    Slim::Web::Pages->addPageLinks(
        "icons",
        {
            'PLUGIN_SUGARCUBEQP' =>
              'plugins/SugarCube/html/images/sugarcube_svg.png'
        }
    );
    Slim::Web::Pages->addPageFunction( "$urlBase/quickplay.html",
        \&handleWebQP );
    Slim::Web::HTTP::CSRF->protectURI("$urlBase/quickplay.html");

    if ( UNIVERSAL::can( "Slim::Plugin::Base", "addWeight" ) ) {
        Slim::Plugin::Base->addWeight( "PLUGIN_SUGARCUBELV",  $sugarlvweight );
        Slim::Plugin::Base->addWeight( "PLUGIN_SUGARCUBEHIS", $sugarhisweight );
        Slim::Plugin::Base->addWeight( "PLUGIN_SUGARCUBEQP",  $sugarhisweight );
    }
}

# Auto Mix page: start the mix and say so
sub handleWebQP {
    my ( $client, $params ) = @_;
    $client = Slim::Player::Client::getClient( $params->{player} ) || $client;
    if ($client) {
        AutoStartMix($client);
        $params->{sc_message} =
          sprintf( string('PLUGIN_SC_WEB_QP_STARTED'), $client->name() );
        $params->{sc_live} = $htmlTemplateLV . '?player='
          . URI::Escape::uri_escape_utf8( $client->id );
        $params->{sc_off} = string('PLUGIN_SC_WEB_QP_OFF') unless active($client);
    }
    else { $params->{sc_message} = string('PLUGIN_SC_WEB_NOPLAYER'); }
    return Slim::Web::HTTP::filltemplatefile( $htmlQuickPlay, $params );
}

# shared by Live View and History
sub _webCommon {
    my ( $client, $params ) = @_;
    my $refresh = preferences('server')->get('refreshRate') || 30;
    $refresh = 10 if $refresh < 10;
    $params->{refreshRate} = $refresh * 1000;
    $params->{size} = $prefs->get('sugarlviconsize') || 100;
    if ( !$client ) {
        $params->{sc_message} = string('PLUGIN_SC_WEB_NOPLAYER');
        return;
    }
    my $cp = $prefs->client($client);
    my $n  = $cp->get('sugarcube_trackcount')  || 0;
    my $r  = $cp->get('sugarcube_randomcount') || 0;
    $params->{sc_player} = $client->id;
    $params->{sc_stats}  = sprintf( string('PLUGIN_SC_WEB_STATS'),
        $n, $r, $n ? 100 * $r / $n : 0 );
    my $when = $cp->get('sugarcube_stats_random_time');
    $params->{sc_lastrandom} = sprintf( string('PLUGIN_SC_WEB_LASTRANDOM'),
        $cp->get('sugarcube_randomtrack') || '-', $when )
      if $when;
    $params->{sc_master} = sprintf( string('PLUGIN_SC_WEB_SLAVE'),
        $client->name(), $client->master()->name() )
      if Slim::Player::Sync::isSlave($client);
    $params->{sc_canrate} =
      Slim::Utils::PluginManager->isEnabled('Plugins::RatingsLight::Plugin') ? 1 : 0;
}

sub handleWebListHistory {
    my ( $client, $params ) = @_;
    $client = Slim::Player::Client::getClient( $params->{player} ) || $client;
    _webCommon( $client, $params );
    $params->{sc_history} =
      [ map { _webRow($_) } Plugins::SugarCube::Breakout::historyRows($client) ]
      if $client;
    return Slim::Web::HTTP::filltemplatefile( $htmlTemplate, $params );
}

# a track row for the templates: rating in percent and stars, dates as text
sub _webRow {
    my $row = shift;
    return undef unless $row;
    my %r = %$row;
    my $rating = $r{rating};
    $rating = 0 if !defined $rating || $rating !~ /^\d+$/ || $rating < 10;
    $r{ratingpct} = $rating;
    $r{stars}     = Plugins::SugarCube::Breakout::starsText($rating);
    $r{playcount} = 0 if !defined $r{playcount} || $r{playcount} !~ /^\d+$/;
    $r{lastplayed} = ( defined $r{lastplayed} && $r{lastplayed} =~ /^\d+$/ && $r{lastplayed} > 0 )
      ? Slim::Utils::DateTime::shortDateF( $r{lastplayed} ) . ' '
      . Slim::Utils::DateTime::timeF( $r{lastplayed} )
      : '';
    $r{genres} =~ s/;/, /g if defined $r{genres};
    $r{cover} = 0 if !defined $r{cover} || $r{cover} eq '';
    $r{sourcetext} = string( 'PLUGIN_SC_SRC_' . $r{source} ) if $r{source};
    return \%r;
}

# the control panel above the Live View
sub _webControls {
    my ( $client, $params ) = @_;
    my $sp  = Plugins::SugarCube::Breakout::smartPrefs($client);
    my $way = currentWay($client);
    $params->{sc_on} = active($client) ? 1 : 0;
    $params->{sc_way} = $way;
    $params->{sc_ways} = [
        map {
            my $missing = wayMissing( $client, $_ );
            { id => $_, name => string( 'PLUGIN_SC_WAY_' . uc($_) ),
              desc => string( $missing ne '' ? $missing : 'PLUGIN_SC_WAY_' . uc($_) . '_DESC' ),
              missing => $missing ne '' ? 1 : 0,
              active  => ( $params->{sc_on} && $_ eq $way ) ? 1 : 0 }
        } qw(similar anchors moods free)
    ];
    my $R = referenceUrls($client);
    my $tags = Plugins::SugarCube::Breakout::hasMoodTags();
    my $here = !_isStream( _currentUrl($client) );
    $params->{sc_anchors} = [
        map { { id => $_, way => length($_) == 1 ? 'anchors' : 'moods', set => $R->{$_} ne '' ? 1 : 0, canset => $here ? 1 : 0,
                letter => length($_) == 1 ? uc($_) : string( 'PLUGIN_SC_MOOD_' . uc($_) ),
                word   => length($_) == 1 ? 0 : 1,
                unset  => string( length($_) > 1 && $tags ? 'PLUGIN_SC_WAY_BYTAGS' : 'PLUGIN_SC_WAY_NOANCHOR' ),
                clear  => string( 'PLUGIN_SC_ANCHOR_' . uc($_) . '_CLEAR' ),
                label => Plugins::SugarCube::Breakout::trackLabel( $R->{$_} ) } } qw(a b fast slow)
    ];
    # what to do next with the two tracks, unless the way is running already
    $params->{sc_hints} = [
        map { { way => $_->{id}, text => $_->{missing} ? $_->{desc} : string('PLUGIN_SC_WAY_READY') } }
        grep { ( $_->{id} eq 'anchors' || $_->{id} eq 'moods' ) && !$_->{active} } @{ $params->{sc_ways} }
    ];
    $_->{desc} = string( 'PLUGIN_SC_WAY_' . uc( $_->{id} ) . '_DESC' ) foreach @{ $params->{sc_ways} };
    my $st = $rhythm{$client} || {};
    if ( $params->{sc_on} && ( $way eq 'anchors' || $way eq 'moods' ) ) {
        $params->{sc_lengths} = [
            { key => 'sugarcube_rhythm_fast', value => $sp->{sugarcube_rhythm_fast},
              name => phaseName( $client, 'a' ) },
            { key => 'sugarcube_rhythm_slow', value => $sp->{sugarcube_rhythm_slow},
              name => phaseName( $client, 'b' ) },
        ];
        $params->{sc_phase} = sprintf( string('PLUGIN_SC_WAY_PHASE'),
            phaseName( $client, $st->{phase} ),
            $st->{count} || 0, $st->{length} || 0 )
          if $st->{phase};
    }
    $params->{sc_minstars}     = $sp->{sugarcube_minstars};
    $params->{sc_profiles}     = [ Plugins::SugarCube::Breakout::profileNames() ];
    $params->{sc_profile}      = $prefs->client($client)->get('sugarcube_profile_active') || '';
}

# LiveView: read from the playlist itself, so it is right at once
sub handleWebList {
    my ( $client, $params ) = @_;
    $client = Slim::Player::Client::getClient( $params->{player} ) || $client;
    _webCommon( $client, $params );

    if ($client) {
        my $cp = $prefs->client($client);
        _webControls( $client, $params );
        my ( $current, $next, $replaceable ) =
          Plugins::SugarCube::Breakout::queueRows($client);
        # where did SugarCube get these two from?
        my %src;
        my @his = grep { defined $_->{url} } Plugins::SugarCube::Breakout::historyRows($client);
        $src{ $_->{url} } ||= $_->{source} foreach @his;
        # (only if they are its latest choices, not if picked by hand)
        my %own = map { $_ => 1 } grep { defined }
          $lastQueued{ $client->id }, $prevQueued{ $client->id };
        # after a restart of LMS only the history still knows its latest choices
        my $restarted = !defined $lastQueued{ $client->id };
        if ($restarted) { $own{ $_->{url} } = 1 foreach grep { $_ } @his[ 0, 1 ]; }
        $_->{source} = $src{ $_->{url} } foreach grep { $_ && $own{ $_->{url} } } $current, $next;
        $params->{sc_current}     = _webRow($current);
        $params->{sc_next}        = _webRow($next);
        $params->{sc_replaceable} = ( $next && $replaceable ) ? 1 : 0;

        # is the waiting track SugarCube's choice, or is it still looking for one?
        my $ours = $cp->get('sugarcube_working')
          || ( $next && ( $lastQueued{ $client->id } || '' ) eq $next->{url} )
          || ( $next && $restarted && $his[0] && $his[0]{url} eq $next->{url} );
        my $type = $cp->get('sugarcube_mix_type') || 0;
        my $isSet = sub { my $v = $cp->get(shift); defined $v && $v ne '' && $v ne '0' && $v ne '(None)' };
        if ( !active($client) ) { $params->{sc_message} = string('PLUGIN_SC_WEB_OFF'); }
        elsif ( _isStream( _currentUrl($client) ) ) {
            $params->{sc_message} = string('PLUGIN_SC_WEB_STREAM');
        }
        elsif ( $mixstatus ne '' ) { $params->{sc_message} = string($mixstatus); }
        elsif ( $type == 2 && !$isSet->('sugarcube_genre') ) {
            $params->{sc_message} = string('PLUGIN_SC_WEB_NOGENRE');
        }
        elsif ( $type == 1 && !$isSet->('sugarcube_filteractive') ) {
            $params->{sc_message} = string('PLUGIN_SC_WEB_NOFILTER');
        }
        elsif ( $next && !$ours ) {
            $params->{sc_message} = string('PLUGIN_SC_WEB_WAITING');
        }
        if ( active($client) && $ours ) {
            my $backend = backendSource();
            $backend = $next->{source} if $restarted && $next && ( $next->{source} || '' ) =~ /^(?:MUSICIP|COMPOSER)$/;
            $params->{sc_mode} = sprintf( string('PLUGIN_SC_WEB_LIST'), string( 'PLUGIN_SC_SRC_'
                  . ( $cp->get('sugarcube_mode') ? 'FREESTYLE' : $backend ) ) );
            my %token = Plugins::SugarCube::Breakout::statusTokens();
            my @rows  = map { _webRow($_) } @{ Plugins::SugarCube::Breakout::getPool($client) };
            $_->{statustext} = string( $token{ $_->{status} } || $_->{status} ) foreach @rows;
            my $chosen = $next ? $next->{url} : '';
            $params->{sc_rows} = [
                ( grep { $_->{status} eq 'OK' && $_->{url} ne $chosen } @rows ),
                ( grep { $_->{status} ne 'OK' && $_->{url} ne $chosen } @rows )
            ];
        }
    }
    return Slim::Web::HTTP::filltemplatefile( $htmlTemplateLV, $params );
}


# LiveView


1;
