# ABOUTME: A sub whose value is a merge (early return, ?:) with a way perl evaluates in its caller's
# ABOUTME: context -- keys, a match, caller, a call of no stated context, `()` -- hands that way `want: caller`.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 'lib';
use Sereal::Decoder ();
use SoN::MOP::Type ();

# Eighth final audit, R11 (trs184-trs200, trd0346-trd0364), R16 (trs338,
# trj068-trj079), R23: the merge of the exits is a Phi of one value per way;
# the way perl evaluates in its caller's context is made in it, threaded in
# (docs/research/2026-12-05-list-assign-targets-and-the-caller-s-context.md,
# part 2): a call or a context-dependent builtin among the ways is marked
# `want: caller`; no list and scalar face are both made.
my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub wire ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $json = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err);
    open my $e, '<', "$f.err" or die $!;
    return ( join( '', <$e> ), $json );
}
# the names of the calls in $sub marked to hand on their caller's context
sub caller_calls ($json, $sub) {
    my $w = eval { Sereal::Decoder->new->decode($json) } or return '';
    return join ' ', sort map { $_->{fields}{name} || $_->{fields}{dispatch_kind} // "?" }
        grep { $_->{op} eq 'Call' && ( $_->{fields}{want} // '' ) eq 'caller' } ( $w->{methods}{$sub}{nodes} // [] )->@*;
}
for my $case (
    [ 'my %e; sub r { my $x = shift; return "t" if $x; keys %e } my @a = r(0); print scalar(@a), "\n";', 'main::r', qr/keys/ ],
    [ 'sub t { my ($f, $x) = @_; $x ? "n" : $f->() } my @a = t(sub { () }, 0); print scalar(@a), "\n";', 'main::t', qr/\S/ ],
    [ 'sub t { my $x = shift; return "n" if $x > 2; $x ? t($x - 1) : () } my @a = t(2); print scalar(@a), "\n";', 'main::t', qr/main::t/ ],
    [ 'sub r { my $x = shift; return "t" if $x; caller } sub w { r(0) } my @a = w(); print scalar(@a), "\n";', 'main::r', qr/caller/ ],
    [ 'sub r { my $x = shift; return "t" if $x; localtime(0) } my @a = r(0); print scalar(@a), "\n";', 'main::r', qr/localtime/ ],
    [ 'sub e0 { () } sub r { my $x = shift; return "t" if $x; e0() } my @a = r(0); print scalar(@a), "\n";', 'main::r', qr/main::e0/ ],
) {
    my ( $src, $sub, $marked ) = @$case;
    my ( $err, $json ) = wire($src);
    unlike $err, qr/GAP/, "lowered: $src";
    like caller_calls( $json, $sub ), $marked, "made in its caller's context: $src";
}
for my $src (
    'my $s = "ab"; sub r { my $x = shift; return "t" if $x; $s =~ /(a)(b)/ } my @a = r(0); print scalar(@a), "\n";',
    'my $y = 3; sub r { my $x = shift; return "t" if $x; $y } my @a = r(0); print scalar(@a), "\n";',
    'my %e; sub r { keys %e } my @a = r(0); print scalar(@a), "\n";',
) {
    my ($err) = wire($src);
    unlike $err, qr/GAP/, "lowered: $src";
}
# (a call in a context the walk knows is not marked: `my $v = f(); $v`)
{
    my ( $err, $json ) = wire('sub f { 1 } sub r { my $v = f(); return 2 if $v > 5; $v } my @a = r(); print "@a\n";');
    is caller_calls( $json, 'main::r' ), '', 'a call made in scalar context is not handed the caller\'s';
}
# (nor a builtin made in a stated context, then returned: `my $p = caller(); $p` -- trs365)
{
    my ( $err, $json ) = wire('sub w { my $p = caller(); $p } print w(), "\n";');
    is caller_calls( $json, 'main::w' ), '', 'a builtin made in scalar context is not handed the caller\'s';
}

done_testing;
