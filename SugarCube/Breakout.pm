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

# 9.0: always-blocked artists and genres are lists of any length
# (one per line or separated by ";"). Older single fields are carried over once.
sub _blockList {
    my ( $client, $key, @old ) = @_;
    my $cp = $prefs->client($client);
    my $v  = $cp->get($key);
    if ( !defined $v ) {
        $v = join( "\n",
            grep { defined $_ && $_ ne '' && $_ ne '0' && $_ ne '(None)' }
            map { $cp->get($_) } @old );
        $cp->set( $key, $v );
    }
    my %seen;
    return grep { $_ ne '' && !$seen{ lc $_ }++ }
      map { ( my $x = $_ ) =~ s/^\s+|\s+$//g; $x } split( /[\r\n;]+/, $v );
}
sub blockedArtists {
    return _blockList( shift, 'sugarcube_blockartists',
        qw(scblockartist_always scblockartist_alwaystwo scblockartist_alwaysthree) );
}
sub blockedGenres {
    return _blockList( shift, 'sugarcube_blockgenres',
        qw(scblockgenre_always scblockgenre_alwaystwo scblockgenre_alwaysthree) );
}

sub getRealRandom {
    my ($url) = _lmsdb()->selectrow_array(
"SELECT url FROM tracks WHERE audio = 1 AND url LIKE 'file:%' ORDER BY random() LIMIT 1"
    );
    return $url;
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
"SELECT tracks.url FROM tracks WHERE tracks.year >= $sugarcube_startyear AND tracks.year <= $sugarcube_endyear AND tracks.secs >= $sugarcube_fs_length_low AND tracks.secs <= $sugarcube_fs_length_high order by random() limit 200";
    }
    elsif ( $sugarcube_filetype == 1 ) {    # mp3
        $sql =
"SELECT tracks.url FROM tracks WHERE tracks.year >= $sugarcube_startyear AND tracks.year <= $sugarcube_endyear AND tracks.secs >= $sugarcube_fs_length_low AND tracks.secs <= $sugarcube_fs_length_high AND tracks.content_type = 'mp3' order by random() limit 200";
    }
    elsif ( $sugarcube_filetype == 2 ) {    # flac
        $sql =
"SELECT tracks.url FROM tracks WHERE tracks.year >= $sugarcube_startyear AND tracks.year <= $sugarcube_endyear AND tracks.secs >= $sugarcube_fs_length_low AND tracks.secs <= $sugarcube_fs_length_high AND tracks.content_type = 'flac' order by random() limit 200";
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
"SELECT tracks.url FROM tracks WHERE (tracks.year >= $sugarcube_startyear AND tracks.year <= $sugarcube_endyear) OR tracks.year = '' AND tracks.secs >= $sugarcube_fs_length_low AND tracks.secs <= $sugarcube_fs_length_high order by random() limit 200";
    }
    elsif ( $sugarcube_filetype == 1 ) {    # mp3
        $sql =
"SELECT tracks.url FROM tracks WHERE tracks.year >= $sugarcube_startyear AND tracks.year <= $sugarcube_endyear OR tracks.year = '' AND tracks.secs >= $sugarcube_fs_length_low AND tracks.secs <= $sugarcube_fs_length_high AND tracks.content_type = 'mp3' order by random() limit 200";
    }
    elsif ( $sugarcube_filetype == 2 ) {    # flac
        $sql =
"SELECT tracks.url FROM tracks WHERE tracks.year >= $sugarcube_startyear AND tracks.year <= $sugarcube_endyear OR tracks.year = '' AND tracks.secs >= $sugarcube_fs_length_low AND tracks.secs <= $sugarcube_fs_length_high AND tracks.content_type = 'flac' order by random() limit 200";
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
"SELECT tracks.url FROM tracks WHERE tracks.secs >= $sugarcube_fs_length_low AND tracks.secs <= $sugarcube_fs_length_high order by random() limit 200";
    }
    elsif ( $sugarcube_filetype == 1 ) {    # mp3
        $sql =
"SELECT tracks.url FROM tracks WHERE tracks.content_type = 'mp3' AND tracks.secs >= $sugarcube_fs_length_low AND tracks.secs <= $sugarcube_fs_length_high order by random() limit 200";
    }
    elsif ( $sugarcube_filetype == 2 ) {    # flac
        $sql =
"SELECT tracks.url FROM tracks WHERE tracks.content_type = 'flac' AND tracks.secs >= $sugarcube_fs_length_low AND tracks.secs <= $sugarcube_fs_length_high order by random() limit 200";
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
    my $dbh = _scdb();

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
    my %h = map { $_->[1] => 1 } @{ $dbh->selectall_arrayref("PRAGMA table_info(History)") };
    foreach my $c (qw(url note source)) { $dbh->do("ALTER TABLE History ADD $c") unless $h{$c}; }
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
    my $dbh = _scdb();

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
    my ($cmp)    = _enc($album);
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

    my $dbh = _scdb();

    if (
           $cmp ne "No Album"
        && $cmp ne "Žádné album"
        && $cmp ne "Intet album"
        && $cmp ne "Kein Album"
        && $cmp ne "Sin álbum"
        && $cmp ne "Ei levyä"
        && $cmp ne "Pas d'album"
        && $cmp ne "Nessun album"
        && $cmp ne "Geen album"
        && $cmp ne "Ingen album"
        && $cmp ne "Brak albumu"
        && $cmp ne "Sem Álbum"
        && $cmp ne "Inget album"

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

    # 9.0: fixed safety net (setting removed); the no-repeat days do the real work
    my $sugarcube_remembertracks = 10;

    $log->debug("\nInsert into Database Playing Track:\n$track\n");

    my $dbh = _scdb();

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

sub DropGenreAndXMas {
    no warnings 'numeric';
    my $client    = shift;
    my $sugarxmas = $prefs->get('sugarxmas');

    my %block = map { lc($_) => 1 } blockedGenres($client);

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

    my @blocked = map { $dbh->quote($_) } blockedArtists($client);

    if (@blocked) {
        $dbh->do(
"UPDATE WorkingSet SET trackingno = 'DROPBLOCKEDARTIST' WHERE WorkingSet.client = $clientid AND WorkingSet.trackingno = 'OK' AND WorkingSet.SCartist IN ("
              . join( ',', @blocked ) . ")"
        ) || die "Could not execute: " . $dbh->errstr;
    }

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
    my $client = shift;
    my $dbh    = _scdb();
    $dbh->do(
"UPDATE WorkingSet SET trackingno = 'DROPPLAYEDALREADY' WHERE client = ? AND trackingno = 'OK' AND temptrack IN (SELECT track FROM TrackTracker WHERE client = ?)",
        undef, ( Slim::Player::Client::id($client) ) x 2
    );
    $dbh->disconnect;
}

# What SugarCube has queued for this player, newest first. Entries from
# before 9.0 alpha 2 have no url: they show, but cannot be played.
sub historyRows {
    my $client = shift;
    my $dbh    = _scdb();
    my $rows   = $dbh->selectall_arrayref(
"SELECT artist, track AS title, album, genre AS genres, albumart AS cover, fullalbum AS albumid, url, note, source FROM History WHERE client = ? ORDER BY id DESC LIMIT 30",
        { Slice => {} }, Slim::Player::Client::id($client)
    ) || [];
    $dbh->disconnect;
    my %live = map { $_->{url} => $_ } trackRows( grep { defined } map { $_->{url} } @$rows );
    return map {
        my $l = defined $_->{url} ? $live{ $_->{url} } : undef;
        delete $_->{url} unless $l;
        $l ? { %$l, note => $_->{note}, source => $_->{source} } : $_;
    } @$rows;
}

sub SaveHistory {
    my ( $client, $row, $note, $source ) = @_;
    my $clientid = Slim::Player::Client::id($client);
    my $dbh      = _scdb();
    $dbh->do(
"INSERT INTO History (client, artist, track, album, genre, albumart, fullalbum, url, note, source) VALUES (?,?,?,?,?,?,?,?,?,?)",
        undef, $clientid,
        @$row{qw(artist title album genres cover albumid url)}, $note, $source
    );
    $dbh->do(
"DELETE FROM History WHERE client = ? AND id NOT IN (SELECT id FROM History WHERE client = ? ORDER BY id DESC LIMIT 30)",
        undef, $clientid, $clientid
    );
    $dbh->disconnect;
}


# =====================================================================
# Smart Pick (2026-12)
# Uses the MusicIP similarity order together with the rating:
#   - candidates keep MusicIP's order (most similar first)
#   - hard floor: minimum stars, no repeat within N days
#   - weighted random pick: similarity weight x rating weight
#   - rated, mood-aware random fallback instead of plain random
# Ratings come from LMS (tracks_persistent), where Ratings Light writes them.
# Stars = floor((rating + 10) / 20): 0-9 unrated, 10-29 = 1, 30-49 = 2,
# 50-69 = 3, 70-89 = 4, 90-100 = 5. A half star counts up (70 = 3.5 -> 4).
# =====================================================================

my %SMART_DEFAULTS = (
    sugarcube_minstars     => 3,     # hard floor 0..5 (0 = off)
    sugarcube_maxstars     => 5,     # upper limit 1..5 (5 = off)
    sugarcube_unratedstars => 3,     # unrated tracks count as this many stars
    sugarcube_ratingweight => 2,     # 0 = rating ignored in the pick, 2 = strong
    sugarcube_simfocus     => 10,    # 0 = always the most similar track
    sugarcube_norepeatdays => 14,    # no repeat within N days (0 = off)
    sugarcube_seedguard    => 1,     # seed from last good track if current is below floor
    sugarcube_discovery    => 0,     # 9.0 "Entdeckungsreise": 0 = off .. 4 = rarely played tracks strongly preferred
    sugarcube_rhythm_fast  => 0,     # mood rhythm: m Fast tracks ...
    sugarcube_rhythm_slow  => 0,     # ... then n Slow tracks (both > 0 = on)
    sugarcube_rhythm_jitter => 0,    # 1 = phase length varies by +-1
    sugarcube_rhythm_source => 0,    # 0 = lively/calm (two example tracks, else Slow/Fast tags), 1 = anchors A and B
    sugarcube_anchor_guard  => 1,    # anchor mode: skip tracks near the other anchor
    sugarcube_anchor_tagguard => 1,  # anchor mode: if both anchors carry Slow/Fast, also check the tag
    sugarcube_anchor_reseed => 6,    # anchor mode: every k-th track of a thread mixes from its anchor (0 = off)
);
my %SMART_TEXT_DEFAULTS = (
    sugarcube_rhythm_subset => '',   # MusicIP filter prefix, e.g. "80er" -> "80er Slow"
    sugarcube_anchor_a      => '',   # anchor track (url) of thread A
    sugarcube_anchor_b      => '',   # anchor track (url) of thread B
    sugarcube_example_fast  => '',   # example of a lively track (url), replaces the Fast tag
    sugarcube_example_slow  => '',   # example of a calm track (url), replaces the Slow tag
);
my @MOOD_GENRES = qw(slow fast);
my %tableProbe;

sub smartDefaults { return {%SMART_DEFAULTS}; }

# 9.0: Smart Pick is always on; Wobble and the TrackStat block are gone.
# Once per player, carry the old settings over so the mix keeps its feel.
sub migrate90 {
    my $client = shift;
    return unless $client;
    my $cp = $prefs->client($client);
    return if ( $cp->get('sugarcube_migrated90') || '' ) eq '1';
    my $old = $cp->get('sugarcube_smartpick');
    if ( defined $old && $old ne '' && $old eq '0' ) {
        # Smart Pick was off: first track / wobble, no rating floor
        my $w = $cp->get('sugarcube_wobble') || 0;
        my %focus = ( 0 => 0, 1 => 3, 2 => 5, 3 => 20 );
        $cp->set( 'sugarcube_simfocus', defined $focus{$w} ? $focus{$w} : 0 );
        $cp->set( 'sugarcube_ratingweight', 0 );
        my $min = 0;
        my $tr = $cp->get('sugarcube_ts_trackrated') || 0;
        if ( $tr =~ /^\d+$/ && $tr > 0 ) {
            my $ts10 = eval { preferences('plugin.TrackStat')->get('rating_10scale') } || 0;
            $min = $ts10 ? ratingToStars( $tr * 10 + 10 ) : $tr + 1;
            $min = 5 if $min > 5;
        }
        $cp->set( 'sugarcube_minstars', $min );
        my $lp = $cp->get('sugarcube_ts_lastplayed') || 0;
        $cp->set( 'sugarcube_norepeatdays', ( $lp =~ /^\d+$/ ) ? $lp : 0 );
        $log->info("SugarCube 9.0: Smart Pick was off, old settings carried over");
    }
    $cp->set( 'sugarcube_migrated90', '1' );
}

sub smartPrefs {
    my $client = shift;
    migrate90($client) if $client;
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

# LMS rating -> stars:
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
    my @m = fetchCandidates( undef, [$url] );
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
    $dbh->{sqlite_unicode} = 1;
    $dbh->sqlite_busy_timeout( ( $prefs->get('sqlitetimeout') || 30 ) * 1000 );
    return $dbh;
}

sub _lmsdb {
    my $dbh = Slim::Schema->storage->dbh();
    $dbh->sqlite_busy_timeout( ( $prefs->get('sqlitetimeout') || 30 ) * 1000 );
    return $dbh;
}

# LMS hands out UTF-8 bytes: decode what we read, encode what we look up.
# (Artists or genres with umlauts could not be blocked before.)
sub _dec { return map { my $x = $_; utf8::decode($x) if defined $x && !utf8::is_utf8($x); $x } @_; }
sub _enc { return map { my $x = $_; utf8::encode($x) if defined $x && utf8::is_utf8($x); $x } @_; }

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

# Returns (join, rating expr, playcount expr, lastplayed expr). Ratings and
# play counts come from the LMS database (tracks_persistent); Ratings Light
# writes there.
sub _ratingSQL {
    my $dbh = shift;
    return ( '', 'NULL', 'NULL', 'NULL' ) unless _hasTable( $dbh, 'tracks_persistent' );
    # one row per track even if the table holds several rows for it; cast to
    # force numeric comparison (text would compare greater than any number)
    return (
        'LEFT JOIN (SELECT urlmd5, MAX(rating) AS rating, MAX(playCount) AS playCount, '
          . 'MAX(lastPlayed) AS lastPlayed FROM tracks_persistent GROUP BY urlmd5) tp ON (tp.urlmd5 = tracks.urlmd5)',
        map { "CAST($_ AS INTEGER)" } qw(tp.rating tp.playCount tp.lastPlayed)
    );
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
    push @{ $g{ $_->[0] } }, _dec( $_->[1] ) foreach @$rows;
    foreach my $id ( keys %g ) {    # base genres first, mood last
        my @all = @{ $g{$id} };
        $g{$id} = [ ( grep { !isMoodGenre($_) } @all ),
            ( grep { isMoodGenre($_) } @all ) ];
    }
    return \%g;
}

# A path from MusicIP as LMS url(s). LMS stores umlauts and other non-ASCII
# characters percent-encoded as UTF-8; the old dirtyencoder() does not, so
# such tracks were never found. Both spellings are looked up.
sub urlsForPath {
    my $path = shift;
    my @u;
    push @u, eval {
        my $p = $path;
        $p =~ s/\\/\//g;    # also MusicIP on Windows with LMS elsewhere
        utf8::encode($p) if utf8::is_utf8($p) && !main::ISWINDOWS;
        Slim::Utils::Misc::fileURLFromPath($p);
    };
    push @u, eval {    # LMS on Windows may use the system code page
        require Encode;
        my $p = Encode::encode( 'cp1252', $path, Encode::FB_CROAK() );
        $p =~ s/\\/\//g;
        Slim::Utils::Misc::fileURLFromPath($p);
    } if main::ISWINDOWS;
    push @u, Plugins::SugarCube::Plugin::dirtyencoder($path);
    my %seen;
    return grep { defined && $_ ne '' && !$seen{$_}++ } @u;
}

my @ROW = qw(url title album genres artist playcount rating lastplayed cover albumid id);

# Metadata of tracks as hashes, by LMS url, in the given order
sub trackRows {
    my @m = fetchCandidates( undef, [@_] );
    my @rows;
    while (@m) {
        my %r;
        @r{@ROW} = splice( @m, 0, scalar @ROW );
        push @rows, \%r;
    }
    return @rows;
}

# Row of a playlist entry, also for tracks that are not in the library
sub _queueRow {
    my ( $client, $index ) = @_;
    my $url = Slim::Player::Playlist::url( $client, $index );
    return undef unless defined $url && $url ne '';
    $url =~ s/^tmp:/file:/i;
    my ($row) = trackRows($url);
    return $row if $row;
    my $track = Slim::Player::Playlist::track( $client, $index );
    return { url => $url, title => Slim::Music::Info::standardTitle( $client, $track ) };
}

# (playing track, next track, 1 if the next one can still be replaced)
sub queueRows {
    my $client = shift;
    my $count  = Slim::Player::Playlist::count($client) || 0;
    return () unless $count;
    my $i = Slim::Player::Source::playingSongIndex($client) || 0;
    my $s = Slim::Player::Source::streamingSongIndex($client);
    $s = $i unless defined $s;
    my $next = $i + 1 < $count ? _queueRow( $client, $i + 1 ) : undef;
    return ( _queueRow( $client, $i ), $next, $next && $i + 1 > $s ? 1 : 0 );
}

# Tracks the listener has rejected ("not this one"): not queued again for
# 12 hours, or until LMS restarts
my %rejected;
sub reject {
    my ( $client, $url ) = @_;
    $rejected{ Slim::Player::Client::id($client) }{$url} = time();
    my $dbh = _scdb();    # it was not played, so it leaves the history
    $dbh->do( "DELETE FROM History WHERE id = (SELECT MAX(id) FROM History WHERE client = ? AND url = ?)",
        undef, Slim::Player::Client::id($client), $url );
    $dbh->disconnect;
}
sub rejectedUrls {
    my $client = shift;
    my $r = $rejected{ Slim::Player::Client::id($client) } || {};
    foreach ( keys %$r ) { delete $r->{$_} if time() - $r->{$_} > 12 * 3600; }
    return keys %$r;
}

# Rating (0-100) as text in half stars, "" if unrated: 70 -> 3 1/2
sub starsText {
    my $r = shift;
    return '' if !defined $r || $r !~ /^\d+$/ || $r < 10;
    my $half = int( $r / 10 + 0.5 );
    $half = 10 if $half > 10;
    my $n = int( $half / 2 );
    return ( $n || '' ) . ( $half % 2 ? "\x{BD}" : '' );
}

my %STATUS = (
    OK                => 'PLUGIN_SC_ST_OK',
    DROPBLOCKEDARTIST => 'PLUGIN_SC_ST_BLOCKEDARTIST',
    DROPBLOCKEDGENRE  => 'PLUGIN_SC_ST_BLOCKEDGENRE',
    DROPARTIST        => 'PLUGIN_SC_ST_ARTIST',
    DROPALBUMS        => 'PLUGIN_SC_ST_ALBUM',
    DROPTSLASTPLAYED  => 'PLUGIN_SC_ST_LASTPLAYED',
    DROPPLAYEDALREADY => 'PLUGIN_SC_ST_PLAYED',
    DROPTSRATING      => 'PLUGIN_SC_ST_RATING',
    DROPDUP           => 'PLUGIN_SC_ST_DUP',
    DROPINQUEUE       => 'PLUGIN_SC_ST_INQUEUE',
    DROPREJECTED      => 'PLUGIN_SC_ST_REJECTED',
);
sub statusTokens { return %STATUS; }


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
            undef, _enc(@uniq)
        ) || [];
        @$_[ 0 .. 3 ] = _dec( @$_[ 0 .. 3 ] ) foreach @$rows;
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
"SELECT temptrack AS url, SCtrack AS title, SCalbum AS album, SCgenres AS genres, SCartist AS artist, SCplaycount AS playcount, SCrating AS rating, SClastplayed AS lastplayed, cover, album AS albumid, trackid AS id, trackingno AS status FROM WorkingSet WHERE client = ? ORDER BY id ASC",
        { Slice => {} }, $clientid
    ) || [];
    $dbh->disconnect;

    # The list was saved when MusicIP answered. Ratings and play counts may
    # have changed since then (a click in the Live View), so read them again.
    my %live = map { $_->{url} => $_ }
      trackRows( grep { defined } map { $_->{url} } @$rows );
    foreach my $row (@$rows) {
        my $l = defined $row->{url} ? $live{ $row->{url} } : undef;
        next unless $l;
        $row->{$_} = $l->{$_} || 0 foreach qw(rating playcount lastplayed);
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
    my %drop = map { $_ => 'DROPREJECTED' } rejectedUrls($client);
    $drop{$_} = 'DROPINQUEUE' foreach _playlistUrls($client);
    return unless %drop;
    my $dbh  = _scdb();
    my $rows = $dbh->selectall_arrayref(
"SELECT id, temptrack FROM WorkingSet WHERE client = ? AND trackingno = 'OK'",
        undef, Slim::Player::Client::id($client)
    ) || [];
    my $upd = $dbh->prepare("UPDATE WorkingSet SET trackingno = ? WHERE id = ?");
    foreach (@$rows) { $upd->execute( $drop{ $_->[1] }, $_->[0] ) if $drop{ $_->[1] }; }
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
# are there tracks tagged Fast and tracks tagged Slow? (checked every 10 minutes)
my %moodTags;
sub hasMoodTags {
    return $moodTags{ok} if $moodTags{time} && time() - $moodTags{time} < 600;
    my $n = 0;
    eval {
        my $dbh = _lmsdb();
        foreach my $m ( 'fast', 'slow' ) {
            my ($id) = $dbh->selectrow_array(
"SELECT genre_track.track FROM genre_track JOIN genres ON (genres.id = genre_track.genre) WHERE lower(genres.name) = ? LIMIT 1",
                undef, $m
            );
            $n++ if $id;
        }
        1;
    } or $log->error("SugarCube hasMoodTags failed: $@");
    %moodTags = ( ok => $n == 2 ? 1 : 0, time => time() );
    return $moodTags{ok};
}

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
    my %inList = map { $_ => 1 } _playlistUrls($client), rejectedUrls($client);
    return undef if $inList{$url};
    my %blockA = map { $_ => 1 } blockedArtists($client);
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
    my $dis = $sp->{sugarcube_discovery} || 0;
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
        if ( $dis > 0 ) {    # Entdeckungsreise: rarely played tracks weigh more
            my $pc = ( defined $row->{playcount} && $row->{playcount} =~ /^\d+$/ )
              ? $row->{playcount} : 0;
            $w *= ( 1 + $pc )**( -0.25 * $dis );
        }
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
        @g = _dec( @{ $r || [] } );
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
        my @blockG = map { lc($_) } blockedGenres($client);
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
            undef, _enc(@bind)
        ) || [];
        @$_[ 0 .. 3 ] = _dec( @$_[ 0 .. 3 ] ) foreach @$rows;
        return 1 unless @$rows;

        # Player memory from sugarcube.db
        my $clientid = Slim::Player::Client::id($client);
        my $sdb      = _scdb();
        my %playedT  = map { lc($_) => 1 } @{
            $sdb->selectcol_arrayref(
                "SELECT track FROM TrackTracker WHERE client = ?",
                undef, $clientid ) || []
        };
        my %recentA = map { $_ => 1 } @{
            $sdb->selectcol_arrayref(
                "SELECT SCartist FROM ArtistTracker WHERE client = ?",
                undef, $clientid ) || []
        };
        my %recentL = map { $_ => 1 } @{
            $sdb->selectcol_arrayref(
                "SELECT SCalbum FROM AlbumTracker WHERE client = ?",
                undef, $clientid ) || []
        };
        $sdb->disconnect;
        my %blockA = map { $_ => 1 } blockedArtists($client);

        my %inList = map { $_ => 1 } _playlistUrls($client), rejectedUrls($client);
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
            join( ';', @{ $g->{ $pick->[6] } || [] } ),
            $pick->[4], $pick->[5]
        );
        1;
    } or $log->error("SugarCube getRatedRandom failed: $@");
    return @res;
}

1;
__END__
