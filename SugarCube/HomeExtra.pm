# Row for Material's home screen (Material settings: home screen items).
# Only loaded if the installed Material Skin offers it.
# Copyright (C) 2026 Capricorn, GNU General Public License v3.0,
# WITHOUT ANY WARRANTY (full text in README.md).

package Plugins::SugarCube::HomeExtra;

use strict;
use base qw(Plugins::MaterialSkin::HomeExtraBase);
use Plugins::SugarCube::Menu;

sub initPlugin {
    my $class = shift;
    $class->SUPER::initPlugin(
        feed => sub {
            my ( $client, $cb ) = @_;
            $cb->( { items => $client ? [ Plugins::SugarCube::Menu::historyItems($client) ] : [] } );
        },
        tag   => 'sugarcubehome',
        extra => {
            title       => 'PLUGIN_SUGARCUBEHIS',
            icon        => Plugins::SugarCube::Plugin->_pluginDataFor('icon'),
            needsPlayer => 1,
        },
    );
}

sub getDisplayName { return 'PLUGIN_SUGARCUBEHIS'; }
sub playerMenu     { return undef; }
sub _pluginDataFor {
    my ( $class, $key ) = @_;
    return Plugins::SugarCube::Plugin->_pluginDataFor($key);
}

1;
