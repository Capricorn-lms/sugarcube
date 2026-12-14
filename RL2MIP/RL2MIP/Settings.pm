# RL2MIP settings page
# Copyright (C) 2026 Capricorn - GNU GPL v3 or later, see LICENSE.txt

package Plugins::RL2MIP::Settings;

use strict;
use base qw(Slim::Web::Settings);
use Slim::Utils::Prefs;

my $prefs = preferences('plugin.rl2mip');

sub name { return 'PLUGIN_RL2MIP'; }
sub page { return 'plugins/RL2MIP/settings/basic.html'; }

sub handler {
    my ( $class, $client, $params, $callback, @args ) = @_;

    if ( $params->{saveSettings} ) {
        my $ports = join ',', Plugins::RL2MIP::Plugin::portsFrom( $params->{ports} );
        $prefs->set( 'ports', $ports ) if $ports ne '';
        # field is "mip_host": "host" is LMS's own web address
        my $host = $params->{mip_host};
        $host =~ s/\s+//g if defined $host;
        $prefs->set( 'host', $host ) if defined $host && $host ne '' && $host !~ /:/;
        foreach my $k (qw(export_ratings export_plays)) {
            $prefs->set( $k, $params->{$k} ? 1 : 0 );
        }
        my $f = $params->{flush};
        $prefs->set( 'flush', $f ) if defined $f && $f =~ /^[012]$/;
        my $t = $params->{timeout};
        $prefs->set( 'timeout', $t ) if defined $t && $t =~ /^\d+$/ && $t >= 2 && $t <= 120;
        my $m = $params->{catchup_minutes};
        $prefs->set( 'catchup_minutes', $m ) if defined $m && $m =~ /^\d+$/ && $m >= 1 && $m <= 240;
        foreach my $k (qw(path_lms path_mip)) {
            my $v = defined $params->{$k} ? $params->{$k} : '';
            $v =~ s/^\s+|\s+$//g;
            $prefs->set( $k, $v );
        }
    }
    if ( $params->{fullsync} ) {
        $params->{fullsyncstarted} = Plugins::RL2MIP::Plugin::startFullSync();
    }

    $params->{prefs}{$_} = $prefs->get($_)
      foreach qw(host ports timeout export_ratings export_plays flush catchup_minutes path_lms path_mip);
    $params->{rlstatus} = Plugins::RL2MIP::Plugin::status();

    return $class->SUPER::handler( $client, $params, $callback, @args );
}

1;
