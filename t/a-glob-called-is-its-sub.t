# ABOUTME: `my $g = *f; $g->()` calls the sub of the glob: the Call names it in full,
# ABOUTME: as a call by name does, in the glob's own package.
use 5.42.0;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::Wire ();

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;

# called($src) -> the names of the subs that the program's direct calls name.
sub called ($src) {
    my $file = "$dir/" . $n++ . '.pl';
    open my $fh, '>', $file or die "open $file: $!";
    say {$fh} "use 5.42.0;\n$src";
    close $fh or die "close $file: $!";
    my $wire = SoN::Wire::by_name( Sereal::Decoder->new->decode( qx{$^X -Ilib -MO=-q,SoN,sereal $file 2>$dir/err} ) );
    return join ' ', map { $_->{fields}{name} // $_->{name} } grep { $_->{op} eq 'Call' && ( $_->{fields}{dispatch_kind} // $_->{dispatch_kind} // '' ) eq 'direct' } $wire->{methods}{'main::__PROGRAM__'}{nodes}->@*;
}

is called('sub f { [] } my $g = *f; my $x = $g->();'), 'main::f', 'a glob of main';
is called('sub f { [] } my $g = *f; my $x = &$g();'),  'main::f', '... called with &';
is called('package P { sub f { 1 } my $g = *f; my $x = $g->(); }'),       'P::f',    'one of another package';
is called('package P { my $g = *main::f; my $x = $g->(); } sub f { 1 }'), 'main::f', 'one of main, from there';

done_testing;
