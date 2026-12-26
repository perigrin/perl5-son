# ABOUTME: Shapes chalk's lib is written in whose wires broke a rule of SoN::Verify (chalk's
# ABOUTME: wire-verify.t names the subs): each verifies clean, and deparsed answers as perl.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

use SoN::Deparse;
use SoN::Verify;

my $dir = tempdir(CLEANUP => 1);
my $head = "use v5.42; use experimental 'class';\n";

sub file_of ($src) { state $n = 0; my $f = "$dir/g" . $n++ . '.pl'; open my $fh, '>', $f or die $!; print $fh $src; close $fh; return $f }
sub run_perl ($src) { my $f = file_of($src); return scalar qx(/usr/bin/timeout 10 $^X $f 2>/dev/null) }

for my $case (
    [ 'a slice of what a call hands back (Builder::num_operands)',
        q{sub ins { return [ 4, 5, 6 ] } sub ops ($v) { return map { my $n = $_; $n = $n - 1 while $n > 4; $n } ins()->@[ 0, 1 ] } say join ',', ops(1);} ],
    [ 'a slice of a field (FilterComposite::_annotation_semirings)',
        q{class P { field $s :param; field $c; method most () { $c //= [ grep { defined $_ } $s->@[ 0 .. $s->$#* - 1 ] ]; return $c->@* } } say join ',', P->new( s => [ 1, undef, 3, 4 ] )->most;} ],
    [ 'a slice of what a method hands back in a foreach (ReferenceFlow::_walk)',
        q{class V { field $i = [ 7, 8, 9 ]; method inputs () { return $i } } my $v = V->new; sub walk ($n) { my $t = 0; for my $x ( grep { defined } $n->inputs->@[ 0, 2 ] ) { $t += $x } return $t } say walk($v);} ],
    [ 'a my array read in a grep an arm returns (Ref::_reshaped)',
        q{sub nodes ($a) { return map { $_ * $a } 1 .. 4 } sub f ($a, $i) { return 1 unless defined $a; my @all = nodes($a); if ( $a == 2 ) { return scalar grep { my $u = $_; $u > 2 || $u == $i } @all } return scalar grep { $_ > $i } @all } say f( 2, 2 ), f( 3, 5 );} ],
    [ 'a field array pushed in one loop and walked in a condition (ReferenceFlow ADJUST)',
        q{class R { field $nodes :param; field @subs; field $any = 0; ADJUST { for my $s ( $nodes->@* ) { next unless $s; push @subs, $s } $any = 1 if ( grep { $_ > 1 } $nodes->@* ) && grep { $_ > 2 } $nodes->@*; } method any () { return $any } } say R->new( nodes => [ 0, 2, 3 ] )->any;} ],
    [ 'a call in the caller\'s context, the last of an if in a method (Earley::_scan)',
        q{class E { field $s :param; method add ($x) { return ( $x, $s ) } method scan ($x) { return unless defined $x; my $n = $x * 2; if ( $n > 4 ) { $self->add($n) } else { $self->add(0) } } } my @a = E->new( s => 5 )->scan(3); my $b = E->new( s => 6 )->scan(1); say "@a $b";} ],
    [ 'a die under an unless, a sub\'s last statement (_metaobject_store_known)',
        q{sub out ($w) { die "$w\n" } sub known ($s, $v) { return unless $s eq '/'; my $ok = defined $v; $ok ||= $s eq 'x'; out('no') unless $ok } known( 'a', 1 ); my @r = known( '/', 1 ); eval { known( '/', undef ); 1 } or print $@; say scalar @r;} ],
    [ 'a loop left by last, then a push through each of two elements (Builder::go_round)',
        q{sub go ($lx, $phis, $t) { my @lat = grep { !$_->{dead} } $lx->{l}->@*; return unless @lat; while (1) { my ($in) = grep { $_->{in} } @lat; last unless $in; @lat = grep { !$_->{in} } @lat } my $blk = $lat[0]{b}; my @back; { local $lx->{cur} = $blk; @back = map { $phis->[$_] + 1 } 0 .. $#$phis; $blk = $lx->{cur} } $blk->{term} = [ 'br', 1 ]; for my $i ( 0 .. $#$t ) { push $t->[$i]{in}->@*, $back[$i]; push $t->[$i]{from}->@*, $blk->{n} } } my $t = [ {}, {} ]; go( { l => [ { in => 1 }, { b => { n => 'B' } } ] }, [ 1, 2 ], $t ); say join ' ', map { "$_->{in}[0]$_->{from}[0]" } @$t;} ],
    [ 'an arm whose builtin argument may make a hash, in a grep in a while (Builder::go_round)',
        q{sub go ($t, $in, @lat) { while (1) { last unless $in; my @in = grep { $_->{r} && refaddr( $_->{r} ) != 1 } @lat; $in = 0; push @$t, scalar @in } push @$t, 1 } my $a = []; my @l = ( { r => [] }, undef ); go( $a, 1, @l ); say "@$a ", ref $l[1];} ],
    [ 'a loop over a slice whose body calls what is not known (Builder::num_operands)',
        q{sub ops ($v) { return map { my $n = $_; $n = $n->i->[0] while $n->o && $n->i->[0]; $n } $v->i->@[ 0, 1 ] } package Q { sub i { $_[0]{i} } sub o { 0 } } my $q = bless { i => [ ( bless {}, 'Q' ) x 2 ] }, 'Q'; say scalar( my @x = ops($q) );} ],
) {
    my ( $what, $src ) = $case->@*;
    $src = $head . $src . "\n";
    subtest $what => sub {
        my $f = file_of($src);
        my $w = eval { Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err) ) };
        open my $e, '<', "$dir/err" or die; my $err = do { local $/; <$e> } =~ s/^\S+ syntax OK\n//mr;
        is $err, '', 'the producer says nothing';
        ok $w, 'a wire' or return;
        is [ map {"$_->{graph}#$_->{node} $_->{op} $_->{rule}: $_->{detail}"} SoN::Verify::verify($w)->{violations}->@* ], [], 'no violation';
        my $d = SoN::Deparse->new;
        my $out = $d->render($w) // return note 'not rendered: ' . $d->gap;
        is run_perl($out), run_perl($src), 'as perl' or diag $out;
    };
}

done_testing;
