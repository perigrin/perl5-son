# ABOUTME: `$x++` after `local($x)` in the same argument list yields 0, as perl's post-increment of an
# ABOUTME: undef scalar does: the wire's value is the old read made defined, not the read (seventh final audit, V9).
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();

# THE DEFECT (seventh final audit, class V9): `f(local($x), $x++)` with
# `our $x = 1` is `1,0` in perl and the wire passed the read itself, typed Int
# from the `$x = 1` before the local, so no `// 0` was made: `1,u`.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub call_inputs ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $w = Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>/dev/null) );
    my %by = map { ( $_->{id} => $_ ) } $w->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    my ($call) = grep { $_->{op} eq q{Call} && $_->{fields}{name} eq 'main::f' } values %by;
    return [ map { $by{$_}{op} } $call->{inputs}->@* ];
}
for my $src (
    'our $x = 1; sub f { join ",", map { $_ // "u" } @_ } print f(local($x), $x++), "$x\n";',
    'our $x = 1; sub f { join ",", map { $_ // "u" } @_ } print f(local($x), $x++, $x), "$x\n";',
) {
    my $in = call_inputs($src);
    isnt $in->[1], 'EntryDef', "the post-increment's value is not the read: $src";
}
done_testing;
