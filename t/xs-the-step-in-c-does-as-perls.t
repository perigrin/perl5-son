# ABOUTME: The walk's step in C leaves what the Perl step leaves, over every step of perl's own modules
# ABOUTME: (28,000) and a program of its special cases; the simple ops are done whole in C.
use v5.42.0;
use Test::More;
use Config;
use File::Temp qw(tempdir);

use FindBin qw($Bin);

my $dir = tempdir( CLEANUP => 1 );

# steps($program, $perl) -> the log of its translation, and what the producer said
sub steps ( $program, $perl ) {
    local $ENV{SON_PP} = $perl;
    local @ENV{qw(PERL_HASH_SEED PERL_PERTURB_KEYS)} = ( 0, 0 );
    local $ENV{STEP_LOG} = "$dir/log";
    system join( ' ', map {"'$_'"} $^X, ( map {"-I$_"} "$Bin/lib", @INC ), '-MO=-q,SoN,sereal,not_package=SoN', '-MStepLog', $program ) . " >$dir/out 2>$dir/err";
    # (where the loader keeps a file it made is an address)
    my @log = map {s{/loader/0x\w+/}{/loader/}gr} do { open my $fh, '<', "$dir/log" or die $!; <$fh> };
    return ( [ grep { !/\Aperl: / } @log ], [ map {/\Aperl: (\w+)/} @log ], do { local ( @ARGV, $/ ) = "$dir/err"; <> } );
}

my %handed;
sub same ( $program, $what ) {
    my ( $want, undef, $said ) = steps( $program, 1 );
    my ( $got, $handed, $says ) = steps( $program, 0 );
    $handed{$_}++ for @$handed;
    my @wrong = grep { ( $got->[$_] // '' ) ne $want->[$_] } 0 .. $#$want;
    is( scalar @$got, scalar @$want, "$what: as many steps" );
    is( scalar @wrong, 0, "$what: each leaves the same" );
    diag "step $_\nperl: $want->[$_]   C: ", $got->[$_] // 'none' for @wrong[ 0 .. ( $#wrong > 3 ? 3 : $#wrong ) ];
    # (a warning of perl's names the Perl line that called the C)
    s/ at \S+ line \d+\.$//gm for $says, $said;
    is( $says, $said, "$what: and says the same" );
    return $want;
}

my @steps = same( "$Bin/lib/step-program.pl", 'the special cases' )->@*;
push @steps, same( "$Config{privlibexp}/$_", $_ )->@* for qw(Pod/Simple.pm Text/Balanced.pm Getopt/Long.pm JSON/PP.pm);

# WHAT WAS ASKED, and that the C did it: a step handed on is one of the special cases
my %asked;
$asked{ s/\|.*//sr }++ for @steps;
cmp_ok( $asked{$_} // 0, '>', 1_000, "$_ asked about" ) for qw(padsv const nextstate pushmark null gv);
ok( $SoN::XS::PERL{'SoN::FromOptree::_step'} || do { require SoN::FromOptree; $SoN::XS::PERL{'SoN::FromOptree::_step'} }, 'the step runs in C' );
is( $handed{nextstate} // 0, 0, 'no nextstate is handed to Perl' );
cmp_ok( ( $handed{$_} // 0 ) / ( $asked{$_} || 1 ), '<', 0.5, "most $_ are done in C" ) for qw(pushmark padsv const null gv);
note join ' ', map {"$_ $handed{$_}/$asked{$_}"} grep { $handed{$_} } qw(padsv const null gv lineseq enter);

done_testing;
