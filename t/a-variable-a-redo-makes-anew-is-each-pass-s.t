# ABOUTME: A bare block `redo` repeats makes its `my` variables anew each time, as a loop does: a closure's captures
# ABOUTME: of them say so (fresh_each_pass), and one made outside the block, or in a block nothing repeats, does not.
use v5.42;
use Test::More;
use B ();
use SoN::FromOptree ();

my @got;
sub captures ($code) {
    my $cv = B::svref_2object($code);
    my @anon;
    B::walkoptree( $cv->ROOT, 'note_anoncode' );
    @anon = splice @got;
    return join ',', sort map { SoN::FromOptree::_captures_renewed_per_pass( $cv, $_, SoN::FromOptree::_anoncode_capture_info( $cv, $_ ) ) } @anon;
}
sub B::OP::note_anoncode ( $op, @ ) { push @got, $op if $op->name eq 'anoncode' }

my @f;
is captures( sub { my $j = 0; { my $n = $j; my @a; push @f, sub { $n; @a; $j }; redo if ++$j < 3 } } ), '$n,@a', 'redo of a bare block';
is captures( sub { my $j = 0; { my $n = $j; push @f, sub { $n; $j } } } ), '', 'a bare block, no redo';
is captures( sub { my $j = 0; R: { my $n = 1; { my $m = 2; push @f, sub { $n; $m; $j }; redo R if ++$j < 3 } } } ), '$m,$n', 'redo of an outer block by its label';
is captures( sub { my $j = 0; { my $n = 1; { my $m = 2; push @f, sub { $n; $m; $j }; redo if ++$j < 3 } } } ), '$m', 'redo of the inner block only';
is captures( sub { for my $i ( 1 .. 2 ) { my $n = $i; push @f, sub { $n }; redo if $i > 5 } } ), '$n', 'redo in a loop';
done_testing;
