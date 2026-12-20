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
#   2026-12  v9.0   (alpha 8.99.x) Smart Pick only; Wobble, TrackStat block,
#                   Vintage, volume/sleep/fade, recipe, artist mix, Google
#                   Traffic removed; block lists; Entdeckungsreise
# Details: CHANGELOG.md. Distributed at https://github.com/Capricorn-lms/sugarcube
# This modified version is released under the GNU General Public License
# v3.0 (full text in README.md), WITHOUT ANY WARRANTY.
# ---------------------------------------------------------------------

package Plugins::SugarCube::Settings;

use strict;
use base qw(Slim::Web::Settings);
use Slim::Utils::Prefs;

my $prefs = preferences('plugin.SugarCube');

use Slim::Utils::Log;
sub getDisplayName { return 'PLUGIN_SUGARCUBE'; }
my $log = Slim::Utils::Log->addLogCategory(
    {
        'category'     => 'plugin.sugarcube',
        'defaultLevel' => 'WARN',
        'description'  => getDisplayName(),
    }
);

sub name {
    return Slim::Web::HTTP::CSRF->protectName('PLUGIN_SUGARCUBE');
}

sub page {
    return Slim::Web::HTTP::CSRF->protectURI(
        'plugins/SugarCube/settings/settings.html');
}

sub handler {
    my ( $class, $client, $params ) = @_;
    if ( $params->{'saveSettings'} ) {    # SAVE MODE
        my $sugarport = $params->{'sugarport'};
        $prefs->set( 'sugarport', "$sugarport" );
        my $miphosturl = $params->{'miphosturl'};
        $prefs->set( 'miphosturl', "$miphosturl" );
        my $sugardelay = $params->{'sugardelay'};
        $prefs->set( 'sugardelay', "$sugardelay" );
        my $sugarlviconsize = $params->{'sugarlviconsize'};
        $prefs->set( 'sugarlviconsize', "$sugarlviconsize" );
        my $ratingsource = $params->{'sugarcube_ratingsource'};    # 6.50
        $prefs->set( 'sugarcube_ratingsource', $ratingsource )
          if defined $ratingsource && $ratingsource =~ /^[01]$/;
        $prefs->set( 'sugarcube_dupe10', $params->{'sugarcube_dupe10'} ? 1 : 0 );    # 6.18
        my $sugarmipsize = $params->{'sugarmipsize'};
        $prefs->set( 'sugarmipsize', "$sugarmipsize" );
        my $sugarxmas = $params->{'sugarxmas'};
        $prefs->set( 'sugarxmas', "$sugarxmas" );
        my $sqlitetimeout = $params->{'sqlitetimeout'};
        $prefs->set( 'sqlitetimeout', "$sqlitetimeout" );
        my $nasconvertpath = $params->{'nasconvertpath'};
        $prefs->set( 'nasconvertpath', "$nasconvertpath" );
        my $localmediapath = $params->{'localmediapath'};
        $prefs->set( 'localmediapath', "$localmediapath" );
        my $nasconvertpath_2 = $params->{'nasconvertpath_2'};
        $prefs->set( 'nasconvertpath_2', "$nasconvertpath_2" );
        my $localmediapath_2 = $params->{'localmediapath_2'};
        $prefs->set( 'localmediapath_2', "$localmediapath_2" );
        my $sugardpc = $params->{'sugardpc'};
        $prefs->set( 'sugardpc', "$sugardpc" );






    }    # LOAD
    $params->{'prefs'}->{'sugarport'}        = $prefs->get('sugarport');
    $params->{'prefs'}->{'miphosturl'}       = $prefs->get('miphosturl');
    $params->{'prefs'}->{'sugardelay'}       = $prefs->get('sugardelay');
    $params->{'prefs'}->{'sugarlviconsize'}  = $prefs->get('sugarlviconsize');
    $params->{'prefs'}->{'sugarcube_ratingsource'} = $prefs->get('sugarcube_ratingsource') || 0;
    $params->{'prefs'}->{'sugarcube_dupe10'}       = $prefs->get('sugarcube_dupe10') || 0;
    $params->{'prefs'}->{'sugarmipsize'}     = $prefs->get('sugarmipsize');
    $params->{'prefs'}->{'sugarxmas'}        = $prefs->get('sugarxmas');
    $params->{'prefs'}->{'sqlitetimeout'}    = $prefs->get('sqlitetimeout');
    $params->{'prefs'}->{'nasconvertpath'}   = $prefs->get('nasconvertpath');
    $params->{'prefs'}->{'localmediapath'}   = $prefs->get('localmediapath');
    $params->{'prefs'}->{'nasconvertpath_2'} = $prefs->get('nasconvertpath_2');
    $params->{'prefs'}->{'localmediapath_2'} = $prefs->get('localmediapath_2');
    $params->{'prefs'}->{'sugardpc'}         = $prefs->get('sugardpc');

    $params->{'sc_version'} = Plugins::SugarCube::Breakout::scVersion();    # 6.19
    return $class->SUPER::handler( $client, $params );
}
1;

__END__
