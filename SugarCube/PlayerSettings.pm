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

package Plugins::SugarCube::PlayerSettings;

use strict;
use base qw(Slim::Web::Settings);
use Plugins::SugarCube::Plugin;
use Plugins::SugarCube::Breakout;
use Slim::Utils::Prefs;
use Slim::Utils::Log;
use Slim::Utils::DateTime;
use LWP::UserAgent;

my $prefs = preferences('plugin.SugarCube');
my %filterHash = ();
my %GenresHash = ();
my %ReceipesHash = ();
my %ArtistsHash = ();
my $timeoutvalue = 4;

my $log = Slim::Utils::Log->addLogCategory({
	'category'     => 'plugin.sugarcube',
	'defaultLevel' => 'WARN',
	'description'  => getDisplayName(),
});
sub getDisplayName {
	return 'PLUGIN_SUGARCUBE';
}
sub needsClient {
	return 1;
}

sub name {
	return Slim::Web::HTTP::CSRF->protectName('PLUGIN_SUGARCUBE');
}

sub page {
	return Slim::Web::HTTP::CSRF->protectURI('plugins/SugarCube/settings/player.html');
}

sub prefs {
	my ($class,$client) = @_;
	return ($prefs->client($client), qw(scroll fdays));
}

sub handler {
	my ($class, $client, $params, $callback, @args) = @_;
	if ($params->{'saveSettings'})
	{			# Save routine.. pull out the form and save them to disk


	

		my $sugarcube_mode = $params->{'sugarcube_mode'};
		$prefs->client($client)->set('sugarcube_mode', "$sugarcube_mode");		# Standard MusicIP or Freestyle mode
	


		my $sugarcube_alarm_type = $params->{'sugarcube_alarm_type'};
		$prefs->client($client)->set('sugarcube_alarm_type', "$sugarcube_alarm_type");
		
		my $scalarm_filter = $params->{'scalarm_filter'};
		$prefs->client($client)->set('scalarm_filter', "$scalarm_filter");

		my $sugarcube_status = $params->{'sugarcube_status'};
		$prefs->client($client)->set('sugarcube_status', "$sugarcube_status");

		my $sugarcube_upnext = $params->{'sugarcube_upnext'};
		$prefs->client($client)->set('sugarcube_upnext', "$sugarcube_upnext");
		
		my $sugarcube_style = $params->{'sugarcube_style'};
		$prefs->client($client)->set('sugarcube_style', "$sugarcube_style");

		my $sugarcube_variety = $params->{'sugarcube_variety'};
		$prefs->client($client)->set('sugarcube_variety', "$sugarcube_variety");
		
		my $sugarcube_album_song = $params->{'sugarcube_album_song'};
		$prefs->client($client)->set('sugarcube_album_song', "$sugarcube_album_song");
		
		my $sugarcube_mix_type = $params->{'sugarcube_mix_type'};
		$prefs->client($client)->set('sugarcube_mix_type', "$sugarcube_mix_type");

		my $sugarcube_restrict_genre = $params->{'sugarcube_restrict_genre'};
		$prefs->client($client)->set('sugarcube_restrict_genre', "$sugarcube_restrict_genre");
		

		my $sugarcube_genre = $params->{'sugarcube_genre'};
		$prefs->client($client)->set('sugarcube_genre', "$sugarcube_genre");
		
		my $sugarcube_artist = $params->{'sugarcube_artist'};
		$prefs->client($client)->set('sugarcube_artist', "$sugarcube_artist");

		my $sugarcube_morningfilter = $params->{'sugarcube_morningfilter'};
		$prefs->client($client)->set('sugarcube_morningfilter', "$sugarcube_morningfilter");
		
		my $sugarcube_dayfilter = $params->{'sugarcube_dayfilter'};
		$prefs->client($client)->set('sugarcube_dayfilter', "$sugarcube_dayfilter");
		
		my $sugarcube_eveningfilter = $params->{'sugarcube_eveningfilter'};
		$prefs->client($client)->set('sugarcube_eveningfilter', "$sugarcube_eveningfilter");
		
		my $sugarcube_filteractive = $params->{'sugarcube_filteractive'};
		$prefs->client($client)->set('sugarcube_filteractive', "$sugarcube_filteractive");
		

		
		

		


		

		

		my $sugarcube_weighting = $params->{'sugarcube_weighting'};
		$prefs->client($client)->set('sugarcube_weighting', "$sugarcube_weighting");

		my $sugarcube_weightingtxt = $params->{'sugarcube_weightingtxt'};
		$prefs->client($client)->set('sugarcube_weightingtxt', "$sugarcube_weightingtxt");
		



		my $scalarm_genre = $params->{'scalarm_genre'};
		$prefs->client($client)->set('scalarm_genre', "$scalarm_genre");
		
		my $sugarcube_vartist = $params->{'sugarcube_vartist'};
		$prefs->client($client)->set('sugarcube_vartist', "$sugarcube_vartist");


		my $sugarcube_blockartist = $params->{'sugarcube_blockartist'};
		$prefs->client($client)->set('sugarcube_blockartist', "$sugarcube_blockartist");

		my $sugarcube_blockalbum = $params->{'sugarcube_blockalbum'};
		$prefs->client($client)->set('sugarcube_blockalbum', "$sugarcube_blockalbum");
		
		



		

		

		my $sugarcube_filetype = $params->{'sugarcube_filetype'};				# Flac or MP3 used in FreeStyle Mode
		$prefs->client($client)->set('sugarcube_filetype',"$sugarcube_filetype");		

		my $sugarcube_year_on_off = $params->{'sugarcube_year_on_off'};
		$prefs->client($client)->set('sugarcube_year_on_off',"$sugarcube_year_on_off");	# 0=any 1=strict 2=allow empty	

		my $sugarcube_startyear = $params->{'sugarcube_startyear'};
		$prefs->client($client)->set('sugarcube_startyear',"$sugarcube_startyear");	# FS Start Year	
		
		my $sugarcube_endyear = $params->{'sugarcube_endyear'};
		$prefs->client($client)->set('sugarcube_endyear',"$sugarcube_endyear");		# FS End Year
	
		my $sugarcube_fs_length = $params->{'sugarcube_fs_length'};
		$prefs->client($client)->set('sugarcube_fs_length',"$sugarcube_fs_length");		# FS Length
	
		my $sugarcube_display = $params->{'sugarcube_display'};
		$prefs->client($client)->set('sugarcube_display', "$sugarcube_display");

		

		my $sugarcube_clearstats = $params->{'sugarcube_clearstats'};
		if ($sugarcube_clearstats == 1) {
			$prefs->client($client)->set('sugarcube_trackcount',0);
			$prefs->client($client)->set('sugarcube_randomcount',0);
			$log->info("SugarCube Statistics Reset\n");
		}
		
		
		my $sugarcube_clutter = $params->{'sugarcube_clutter'};
		$prefs->client($client)->set('sugarcube_clutter', "$sugarcube_clutter");
		

		# Smart Pick settings: only saved if the form sends them, so an older
		# player.html without these fields does not wipe them
		my $smartKeys = Plugins::SugarCube::Breakout::smartDefaults();
		foreach my $k ( keys %$smartKeys ) {
			if ( defined $params->{$k} && $params->{$k} =~ /^\d+$/ ) {
				$prefs->client($client)->set( $k, $params->{$k} );
			}
		}
		my $smartText = Plugins::SugarCube::Breakout::smartTextDefaults();
		foreach my $k ( keys %$smartText ) {
			if ( defined $params->{$k} ) {
				( my $v = $params->{$k} ) =~ s/^\s+|\s+$//g;
				$prefs->client($client)->set( $k, $v );
			}
		}
		# 9.0: always-blocked artists and genres as lists (one per line)
		foreach my $k (qw(sugarcube_blockartists sugarcube_blockgenres)) {
			if ( defined $params->{$k} ) {
				( my $v = $params->{$k} ) =~ s/\r//g;
				$prefs->client($client)->set( $k, $v );
			}
		}
		# Profiles: apply first (overrides the form), then save as / delete
		if ( defined $params->{'sugarcube_profile_apply'} && $params->{'sugarcube_profile_apply'} ne '' ) {
			Plugins::SugarCube::Breakout::profileApply( $client, $params->{'sugarcube_profile_apply'} );
		}
		if ( defined $params->{'sugarcube_profile_saveas'} && $params->{'sugarcube_profile_saveas'} =~ /\S/ ) {
			Plugins::SugarCube::Breakout::profileSave( $client, $params->{'sugarcube_profile_saveas'} );
		}
		if ( $params->{'sugarcube_anchorstats_reset'} ) {
			Plugins::SugarCube::Breakout::anchorStatsReset($client);
		}
		if ( defined $params->{'sugarcube_profile_delete'} && $params->{'sugarcube_profile_delete'} ne '' ) {
			Plugins::SugarCube::Breakout::profileDelete( $params->{'sugarcube_profile_delete'} );
		}

		my $sugarcube_megasaver = $params->{'sugarcube_megasaver'};
		if ($sugarcube_megasaver == 1) {
		# MEGA SAVE START
			foreach my $player (Slim::Player::Client::clients()) {
				$prefs->client($player)->set('sugarcube_alarm_type', "$sugarcube_alarm_type");
				$prefs->client($player)->set('scalarm_filter', "$scalarm_filter");
				$prefs->client($player)->set('sugarcube_status', "$sugarcube_status");
				$prefs->client($player)->set('sugarcube_upnext', "$sugarcube_upnext");
				$prefs->client($player)->set('sugarcube_style', "$sugarcube_style");
				$prefs->client($player)->set('sugarcube_variety', "$sugarcube_variety");
				$prefs->client($player)->set('sugarcube_album_song', "$sugarcube_album_song");
				$prefs->client($player)->set('sugarcube_mix_type', "$sugarcube_mix_type");
				$prefs->client($player)->set('sugarcube_restrict_genre', "$sugarcube_restrict_genre");
				$prefs->client($player)->set('sugarcube_genre', "$sugarcube_genre");
				$prefs->client($player)->set('sugarcube_artist', "$sugarcube_artist");
				$prefs->client($player)->set('sugarcube_morningfilter', "$sugarcube_morningfilter");
				$prefs->client($player)->set('sugarcube_dayfilter', "$sugarcube_dayfilter");
				$prefs->client($player)->set('sugarcube_eveningfilter', "$sugarcube_eveningfilter");
				$prefs->client($player)->set('sugarcube_filteractive', "$sugarcube_filteractive");
				$prefs->client($player)->set('sugarcube_weighting', "$sugarcube_weighting");
				$prefs->client($player)->set('sugarcube_weightingtxt', "$sugarcube_weightingtxt");
				$prefs->client($player)->set('scalarm_genre', "$scalarm_genre");
				$prefs->client($player)->set('sugarcube_vartist', "$sugarcube_vartist");
				$prefs->client($player)->set('sugarcube_blockartist', "$sugarcube_blockartist");
				$prefs->client($player)->set('sugarcube_blockalbum', "$sugarcube_blockalbum");
				foreach my $k ( 'sugarcube_blockartists', 'sugarcube_blockgenres',
					keys %{ Plugins::SugarCube::Breakout::smartDefaults() },
					keys %{ Plugins::SugarCube::Breakout::smartTextDefaults() } ) {
					$prefs->client($player)->set( $k, $prefs->client($client)->get($k) );
				}

				$prefs->client($client)->set('sugarcube_filetype',"$sugarcube_filetype");		# FreeStyle Mode (mp3/flac)

				$prefs->client($client)->set('sugarcube_mode', "$sugarcube_mode");		# Standard MusicIP or Freestyle mode

				$prefs->client($client)->set('sugarcube_year_on_off',"$sugarcube_year_on_off");	# 0=any 1=strict 2=allow empty	

				$prefs->client($client)->set('sugarcube_startyear',"$sugarcube_startyear");	# FS Start Year	
				$prefs->client($client)->set('sugarcube_endyear',"$sugarcube_endyear");		# FS End Year

				$prefs->client($client)->set('sugarcube_fs_length',"$sugarcube_fs_length");		# FS Length
				
				$prefs->client($player)->set('sugarcube_display', "$sugarcube_display");

		

				if ($sugarcube_clearstats == 1) {
					$prefs->client($player)->set('sugarcube_trackcount',0);
					$prefs->client($player)->set('sugarcube_randomcount',0);
				}
				$prefs->client($player)->set('sugarcube_clutter', "$sugarcube_clutter");
				foreach my $k ( keys %$smartKeys ) {
					if ( defined $params->{$k} && $params->{$k} =~ /^\d+$/ ) {
						$prefs->client($player)->set( $k, $params->{$k} );
					}
				}
			}}
		# MEGA SAVE END	
		
		if ($sugarcube_status == 1) {		#  Additional Activities for SC Dis/Enabled
			Plugins::SugarCube::Plugin::SugarCubeEnabled($client);
		} else {
			Plugins::SugarCube::Plugin::SugarCubeDisabled($client);
		}
		
	}	# LOAD ROUTINE.. PULL IN DATA AND PUT IT INTO THE SCALARS
	
			my $master = Slim::Player::Sync::isMaster($client);  # Returns 1 if true
			my $slave = Slim::Player::Sync::isSlave($client);  # Returns 1 if true
			my $name = Slim::Player::Client::name($client);
			if ($master == 1) {
			$params->{'prefs'}->{'master'}  = "";
			} elsif ($slave == 1) {
			my $sync_master = $client->master()->name();			
			$params->{'prefs'}->{'master'}  = "#### Warning $name is a slave in sync group, make changes at $sync_master ####";
			} else {$params->{'prefs'}->{'master'}  = "";}

# Default set - minimum to work
	my $scube_style = $prefs->client($client)->get('sugarcube_style');
	my $scube_variety = $prefs->client($client)->get('sugarcube_variety');
	if ( $scube_style eq '' ) {
	$prefs->client($client)->set('sugarcube_style', 0);
	$log->debug("SugarCube MIP Style Setting not Set for this client, default set to 0\n");}
	
	if ( $scube_variety eq '' ) {
	$prefs->client($client)->set('sugarcube_variety', 0);
	$log->debug("SugarCube MIP Variety Setting not Set for this client, default set to 0\n");}
	
	my $sugarcube_blockartist = $prefs->client($client)->get('sugarcube_blockartist');
	if ( $sugarcube_blockartist eq '' ) {
	$prefs->client($client)->set('sugarcube_blockartist', 5);
	$log->debug("Block Artist, default set to 5\n");}
	
	my $sugarcube_blockalbum = $prefs->client($client)->get('sugarcube_blockalbum');
	if ( $sugarcube_blockalbum eq '' ) {
	$prefs->client($client)->set('sugarcube_blockalbum', 5);
	$log->debug("Block Album, default set to 5\n");}
	
	
	my $sugarcube_clutter = $prefs->client($client)->get('sugarcube_clutter');
	if ( $sugarcube_clutter eq '' ) {
	$prefs->client($client)->set('sugarcube_clutter', 5);
	$log->debug("Clutter, default set to 5\n");}
	
	
	my $sugarcube_mode = $prefs->client($client)->get('sugarcube_mode');
	if ( $sugarcube_mode eq '' ) {
	$prefs->client($client)->set('sugarcube_mode', 0);		# Standard MusicIP or Freestyle mode
		$log->debug("Default mode set to Standard MusicIP\n");}
	

	my $sugarcube_filetype = $prefs->client($client)->get('sugarcube_filetype');	# FreeStyle mp3/flac



	
#
	$params->{'prefs'}->{'sugarcube_status'}  = $prefs->client($client)->get('sugarcube_status');
	$params->{'prefs'}->{'sugarcube_upnext'}  = $prefs->client($client)->get('sugarcube_upnext');
	$params->{'prefs'}->{'sugarcube_weighting'}  = $prefs->client($client)->get('sugarcube_weighting');	
	$params->{'prefs'}->{'sugarcube_weightingtxt'}  = $prefs->client($client)->get('sugarcube_weightingtxt');
	$params->{'prefs'}->{'sugarcube_style'}  = $prefs->client($client)->get('sugarcube_style');
	$params->{'prefs'}->{'sugarcube_variety'}  = $prefs->client($client)->get('sugarcube_variety');
	$params->{'prefs'}->{'sugarcube_album_song'}  = $prefs->client($client)->get('sugarcube_album_song');
	$params->{'prefs'}->{'sugarcube_mix_type'}  = $prefs->client($client)->get('sugarcube_mix_type');
	$params->{'prefs'}->{'sugarcube_restrict_genre'}  = $prefs->client($client)->get('sugarcube_restrict_genre');
	$params->{'prefs'}->{'scalarm_genre'}  = $prefs->client($client)->get('scalarm_genre');
	$params->{'prefs'}->{'sugarcube_filteractive'} = $prefs->client($client)->get('sugarcube_filteractive');	
	$params->{'prefs'}->{'sugarcube_genre'}  = $prefs->client($client)->get('sugarcube_genre');
	$params->{'prefs'}->{'sugarcube_artist'}  = $prefs->client($client)->get('sugarcube_artist');
	$params->{'prefs'}->{'sugarcube_morningfilter'}  = $prefs->client($client)->get('sugarcube_morningfilter');
	$params->{'prefs'}->{'sugarcube_dayfilter'}  = $prefs->client($client)->get('sugarcube_dayfilter');
	$params->{'prefs'}->{'sugarcube_eveningfilter'}  = $prefs->client($client)->get('sugarcube_eveningfilter');
	$params->{'prefs'}->{'sugarcube_vartist'} = $prefs->client($client)->get('sugarcube_vartist');
	$params->{'prefs'}->{'sugarcube_blockartist'} = $prefs->client($client)->get('sugarcube_blockartist');
			
	$params->{'prefs'}->{'sugarcube_filetype'} = $prefs->client($client)->get('sugarcube_filetype');# Flac or MP3 used in FreeStyle Mode
	$params->{'prefs'}->{'sugarcube_startyear'} = $prefs->client($client)->get('sugarcube_startyear');	# FS Start Year	
	$params->{'prefs'}->{'sugarcube_endyear'} = $prefs->client($client)->get('sugarcube_endyear');	# FS End Year		
	$params->{'prefs'}->{'sugarcube_year_on_off'} = $prefs->client($client)->get('sugarcube_year_on_off');	# 0=any 1=strict 2=allow empty	

	$params->{'prefs'}->{'sugarcube_fs_length'} = $prefs->client($client)->get('sugarcube_fs_length');	# FS Length	
	
	$params->{'prefs'}->{'sugarcube_display'}  = $prefs->client($client)->get('sugarcube_display');
	$params->{'prefs'}->{'sugarcube_clutter'}  = $prefs->client($client)->get('sugarcube_clutter');
	$params->{'prefs'}->{'sugarcube_alarm_type'}  = $prefs->client($client)->get('sugarcube_alarm_type');
	$params->{'prefs'}->{'scalarm_filter'}  = $prefs->client($client)->get('scalarm_filter');	
	$params->{'prefs'}->{'sugarcube_blockalbum'}  = $prefs->client($client)->get('sugarcube_blockalbum');

	$params->{'prefs'}->{'sugarcube_mode'} = $prefs->client($client)->get('sugarcube_mode');		# Standard MusicIP or Freestyle mode
	
	$params->{'prefs'}->{'scubelicense'} = $prefs->get('scubelicense');

	

	
	my $smart = Plugins::SugarCube::Breakout::smartPrefs($client);	# with defaults
	$params->{'prefs'}->{$_} = $smart->{$_} foreach keys %$smart;
	$params->{'prefs'}->{'sugarcube_rhythm_subset'} = Plugins::SugarCube::Breakout::smartText( $client, 'sugarcube_rhythm_subset' );
	$params->{'prefs'}->{'sugarcube_profile_active'} = $prefs->client($client)->get('sugarcube_profile_active') || '';
	$params->{'profiles'} = [ Plugins::SugarCube::Breakout::profileNames() ];
	foreach my $w ( 'a', 'b' ) {
		my $u = Plugins::SugarCube::Breakout::smartText( $client, "sugarcube_anchor_$w" );
		$params->{'prefs'}->{"sugarcube_anchor_${w}_label"} = $u ne '' ? Plugins::SugarCube::Breakout::trackLabel($u) : '-';
	}
	my $as = Plugins::SugarCube::Breakout::anchorStats($client);
	$params->{'prefs'}->{'sugarcube_anchorstats'} = sprintf( '%d passend, %d falsch, %d ohne Tag, %d durch Schutz ausgeschlossen',
		$as->{match} || 0, $as->{mismatch} || 0, $as->{untagged} || 0, $as->{guarded} || 0 );

	$params->{'filters'} = getFilterList();
	$params->{'genres'} = getGenresList();
	$params->{'prefs'}->{'sugarcube_blockartists'} = join( "\n", Plugins::SugarCube::Breakout::blockedArtists($client) );
	$params->{'prefs'}->{'sugarcube_blockgenres'}  = join( "\n", Plugins::SugarCube::Breakout::blockedGenres($client) );
	$params->{'sc_version'} = Plugins::SugarCube::Breakout::scVersion();    # 6.19

	return $class->SUPER::handler($client, $params);
}
sub isPluginsInstalled {
        my $client = shift;
        my $pluginList = shift;
        my $enabledPlugin = 1;
        foreach my $plugin (split /,/, $pluginList) {
                if($enabledPlugin) {
                        $enabledPlugin = grep(/$plugin/, Slim::Utils::PluginManager->enabledPlugins($client));
                }
        }
        return $enabledPlugin;
}
sub getPrefs {return $prefs;}
###
# FILTERS
#
#
sub getFilterList {
	my @filters    = ();
	my %filterHash = ();
	
	my $MMSport = $prefs->get('sugarport');
	my $miphosturl = $prefs->get('miphosturl');

	my $url = 'http://' . $miphosturl . ":$MMSport/api/filters";
	my $ua = LWP::UserAgent->new();
	$ua->timeout($timeoutvalue);
	my $http = $ua->get($url);		
	
	if ($http) {
		@filters = split(/\n/, $http->content);
	}
	my $none = sprintf('(%s)', Slim::Utils::Strings::string('NONE'));
	push @filters, $none;
	foreach my $filter ( @filters ) {
		if ($filter eq $none) {
			$filterHash{0} = $filter;
			next
		}
		$filterHash{$filter} = $filter;
	}
	if ($http->header("Client-Warning") =~ /Internal response/) {
		# did not reach the server at all
	$log->warn("\nMusicIP is NOT Running!");		
	$timeoutvalue = 2;
	}
	return \%filterHash;	
}

####
# GENRES
#
#
sub getGenresList {
	my @filters    = ();
	my %filterHash = ();
	
	my $MMSport = $prefs->get('sugarport');
	my $miphosturl = $prefs->get('miphosturl');

	my $url = 'http://' . $miphosturl . ":$MMSport/api/genres";
	my $ua = LWP::UserAgent->new();
	$ua->timeout($timeoutvalue);
	my $http = $ua->get($url);		
	
	if ($http) {
		@filters = split(/\n/, $http->content);
	}
	my $none = sprintf('(%s)', Slim::Utils::Strings::string('NONE'));
	push @filters, $none;
	foreach my $filter ( @filters ) {
		if ($filter eq $none) {
			$filterHash{0} = $filter;
			next
		}
		$filterHash{$filter} = $filter;
	}
	if ($http->header("Client-Warning") =~ /Internal response/) {
		# did not reach the server at all
	$log->warn("\nMusicIP is NOT Running!");		
	}
	return \%filterHash;
}
####
# ARTISTS
#
#
#
sub grabPlayers {
	my @players    = ();
	my %playersHash = ();
	my $a;
	my @players = Slim::Player::Client::clients();

	foreach my $client ( @players ) {
	for($a=0; $a<$#players+1; $a++) 
	{
	my $players = Slim::Player::Client::name($players[$a]);
		$playersHash{$players} = $players;
	}

	}
	return \%playersHash;
}


1;
__END__