# ABOUTME: SoN::WireBatch's shared wire cache (share => DIR): one compile per distinct input, every
# ABOUTME: input that can change the wire in its key, a hit byte-identical to the fresh compile.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use FindBin;
use lib ( $FindBin::Bin =~ s{/t\z}{}r ) . '/lib';    # (as tools/wire-share-check.pl names it)
use SoN::WireBatch;

my $root  = "$FindBin::Bin/..";
my $dir   = tempdir( CLEANUP => 1 );
my $share = "$dir/share";
sub write_file ( $name, $src ) {
    open my $o, '>', "$dir/$name" or die $!;
    print $o $src;
    close $o;
    return "$dir/$name";
}
sub slurp ($f) { open my $i, '<', $f or return ''; local $/; <$i> }
sub hits () { scalar( () = slurp("$share/hits") =~ /\n/g ) }

local $ENV{SON_XS} = "$root/blib/arch" if -e "$root/blib/arch/auto/SoN/SoN.so";
my $opts = 'sereal,not_package=SoN';
my $p1   = write_file( 'p1.pl', "my \$x = 1;\nprint \$x + 1, qq{\\n};\n" );
my $p2   = write_file( 'p2.pl', "my \$y = 2;\nprint \$y * 3, qq{\\n};\n" );
my $bad  = write_file( 'bad.pl', "print 1 +;\n" );
mkdir "$dir/co";
mkdir "$dir/co/lib";
write_file( 'co/lib/User.pm', "package User;\nsub go { 3 }\n1;\n" );

# THE KEY: everything that can change the bytes, and nothing else.
{
    my $b   = SoN::WireBatch->new( opts => $opts, share => $share );
    my $key = $b->share_key( [ $p1, "$dir/x.srl" ] );
    like $key, qr/\A[0-9a-f]{64}\z/, 'a key is a sha256';
    is $b->share_key( [ $p1, "$dir/elsewhere.srl" ] ), $key, 'OUT is not in the key';
    isnt $b->share_key( [ $p2, "$dir/x.srl" ] ), $key, "the file's bytes and path are";
    isnt SoN::WireBatch->new( opts => "$opts,partial", share => $share )->share_key( [ $p1, 'x' ] ), $key, 'the options are';
    isnt SoN::WireBatch->new( opts => $opts, share => $share, inc => ['lib'] )->share_key( [ $p1, 'x' ] ), $key, 'the -I dirs are';
    isnt SoN::WireBatch->new( opts => $opts, share => $share, modules => ['strict'] )->share_key( [ $p1, 'x' ] ), $key, 'the -M modules are';
    isnt $b->share_key( [ $p1, 'x', $dir ] ), $key, 'the directory it compiles in is';
    {
        local $ENV{PERL_HASH_SEED} = 0;
        isnt $b->share_key( [ $p1, 'x' ] ), $key, 'PERL_HASH_SEED is';
    }
    {
        local $ENV{PERL5LIB} = '/nowhere';
        is $b->share_key( [ $p1, 'x' ] ), $key, 'PERL5LIB is not: a shared compile runs without it';
    }
    is SoN::WireBatch->new( opts => $opts, share => $share, inc => ['lib'] )->share_key( [ 'lib/User.pm', 'x', "$dir/co" ] ),
        $b->share_key( [ 'lib/User.pm', 'x', "$dir/co", 'lib' ] ), "an -I dir is one -I dir, given to the batch or the job";
    {
        my $f = write_file( 'chg.pl', "print 1;\n" );
        my $k = $b->share_key( [ $f, 'x' ] );
        write_file( 'chg.pl', "print 2;\n" );
        isnt $b->share_key( [ $f, 'x' ] ), $k, 'a file changed in place is a new key';
    }
    is $b->share_key( [ "$dir/no-such.pl", 'x' ] ), undef, 'a file that cannot be read has no key (it is compiled, not shared)';
}

# A HIT IS THE FRESH COMPILE'S BYTES; only a compile that ended 0 is kept.
{
    my @seen;
    my $b = SoN::WireBatch->new( opts => $opts, jobs => 2, stderr => 1, share => $share,
        done => sub ( $out, $st ) { push @seen, [ $out, $st, -s $out ] } );
    my @jobs = ( [ $p1, "$dir/a1.srl" ], [ $p2, "$dir/a2.srl" ], [ $bad, "$dir/abad.srl" ], [ 'lib/User.pm', "$dir/au.srl", "$dir/co", 'lib' ] );
    my $st1 = $b->compile(@jobs);
    is hits(), 0, 'the first batch compiles every job';
    my @again = map { [ $_->[0], $_->[1] =~ s/a(\w+)\.srl/b$1.srl/r, $_->@[ 2 .. $#$_ ] ] } @jobs;
    @seen = ();
    my $st2 = $b->compile(@again);
    is hits(), 3, 'the second takes the three that compiled from the cache';
    is $st2->{"$dir/b1.srl"}, 0, 'with status 0';
    is [ sort map { $_->[0] } @seen ], [ sort keys %$st2 ], 'done is called for a hit too';
    ok slurp("$dir/b$_.srl") eq slurp("$dir/a$_.srl") && length slurp("$dir/b$_.srl"), "wire $_ is the one compiled" for 1, 2, 'u';
    ok -e "$dir/b1.srl.err", 'a hit brings its stderr when asked for';
    isnt $st2->{"$dir/bbad.srl"}, 0, 'a failed compile is not kept: compiled again, failing again';
    like slurp("$dir/bbad.srl.err"), qr/syntax error/, 'with its own stderr';
    my $fresh = SoN::WireBatch->new( opts => $opts )->compile( [ $p1, "$dir/c1.srl" ] );
    ok slurp("$dir/c1.srl") eq slurp("$dir/b1.srl"), 'a hit is byte-identical to a compile without the cache';
}

# A SHARED COMPILE RUNS WITHOUT PERL5LIB, which is not in its key.
{
    my $f = write_file( 'inc.pl', "BEGIN { die qq{PERL5LIB reached the compile\\n} if grep { m{/no-such-marker} } \@INC }\nprint 1;\n" );
    local $ENV{PERL5LIB} = "$dir/no-such-marker";
    my $st = SoN::WireBatch->new( opts => $opts, share => $share, stderr => 1 )->compile( [ $f, "$dir/inc.srl" ] );
    is $st->{"$dir/inc.srl"}, 0, 'PERL5LIB is not in the compile' or diag slurp("$dir/inc.srl.err");
}

# NO STDERR ASKED: none left beside OUT, though the cache keeps it.
{
    my $st = SoN::WireBatch->new( opts => $opts, share => $share )->compile( [ $p2, "$dir/d2.srl" ], [ $bad, "$dir/dbad.srl" ] );
    ok -s "$dir/d2.srl" && !-e "$dir/d2.srl.err" && !-e "$dir/dbad.srl.err", 'no OUT.err for a hit or a compile';
}

# THE CHECK: tools/wire-share-check.pl compiles the hits again and compares.
{
    my $check = "$root/tools/wire-share-check.pl";
    my $out   = qx($^X $check $share 50 2>&1);
    is $?, 0, 'the check passes on what the cache handed out' or diag $out;
    like $out, qr/SHARE-CHECK hits 4 sampled 3 same 3 unstable 0 differ 0 gone 0/, 'every hit compiled again, each the same';
    my ($k) = map { $_->{key} } grep { $_->{job}[0] =~ /p1\.pl/ } map { Sereal::Decoder->new->decode( pack 'H*', $_ ) } split /\n/, slurp("$share/hits");
    open my $o, '>>', "$share/$k.srl" or die $!;
    print $o ' ';
    close $o;
    $out = qx($^X $check $share 50 2>&1);
    isnt $?, 0, 'a cached wire that is not the fresh one fails the check';
    like $out, qr/^DIFFER: .*p1\.pl/m, 'by name';
}

done_testing;
