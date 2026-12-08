# ABOUTME: SoN::WireBatch compiles many files through tools/son-fork-server.pl and says each one's
# ABOUTME: status; the wires are -MO's, with the built XS (SON_XS) or without it.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use FindBin;
use lib "$FindBin::Bin/../lib";
use SoN::WireBatch;

my $root = "$FindBin::Bin/..";
my $dir  = tempdir( CLEANUP => 1 );
sub write_file ( $name, $src ) {
    open my $o, '>', "$dir/$name" or die $!;
    print $o $src;
    close $o;
    return "$dir/$name";
}
sub slurp ($f) { open my $i, '<', $f or return ''; local $/; <$i> }

my $opts = 'json,not_package=SoN';
my @files = map { write_file( "p$_.pl", "my \$x = $_;\nprint \$x + 1, qq{\\n};\n" ) } 1 .. 4;
my $bad   = write_file( 'bad.pl', "print 1 +;\n" );
mkdir "$dir/co";
mkdir "$dir/co/lib";
write_file( 'co/lib/Helper.pm', "package Helper;\nsub twice (\$x) { 2 * \$x }\n1;\n" );
write_file( 'co/lib/User.pm',   "package User;\nuse Helper;\nsub go { Helper::twice(3) }\n1;\n" );

sub mo ( $file, $cwd = undef ) {
    my $cd  = defined $cwd ? "cd '$cwd' && " : '';
    my $lib = defined $cwd ? '-Ilib' : '';
    return scalar qx($cd$^X -I$root/lib $lib -MO=-q,SoN,$opts '$file' 2>/dev/null);
}

for my $xs ( -e "$root/blib/arch/auto/SoN/SoN.so" ? ("$root/blib/arch") : (), undef ) {
    my $with = defined $xs ? 'with the built XS' : 'without SON_XS (every job is -MO)';
    local $ENV{SON_XS} = $xs;
    delete $ENV{SON_XS} unless defined $xs;
    my $b = SoN::WireBatch->new( opts => $opts, jobs => 2, stderr => 1 );
    my @jobs = ( ( map { [ $_, "$_.$with.json" ] } @files, $bad ), [ 'lib/User.pm', "$dir/user.$with.json", "$dir/co", 'lib' ] );
    my $st = $b->compile(@jobs);
    is [ sort keys %$st ], [ sort map { $_->[1] } @jobs ], "$with: a status for every job";
    is $st->{"$_.$with.json"}, 0, "$with: $_ compiled" for @files;
    ok slurp("$_.$with.json") eq mo($_), "$with: the wire of $_ is -MO's" for @files;
    ok slurp("$dir/user.$with.json") eq mo( 'lib/User.pm', "$dir/co" ), "$with: a module compiled in its checkout is -MO's";
    isnt $st->{"$bad.$with.json"}, 0, "$with: a file perl rejects has a non-zero status";
    like slurp("$bad.$with.json.err"), qr/syntax error/, "$with: and its stderr is kept";
}

is SoN::WireBatch->new( opts => $opts )->compile(), {}, 'no jobs: nothing to do';

done_testing;
