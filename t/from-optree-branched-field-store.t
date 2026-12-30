# ABOUTME: A method body if/else mutating a field in both arms builds real control flow (zhi 019f5368).
# ABOUTME: Where the value of the if/else or the ternary is used, it is the arm's own, merged as any other is.

use v5.42.0;
use utf8;
use feature 'class';
use Test2::V0;
# AFTER Test2::V0, which re-enables all warnings on import.
no warnings 'experimental::class';

use SoN;
use SoN::FromOptree;
use SoN::Render::Text;

# A branched field mutation (`if(C){$n=$n+5}else{$n=$n+1}`) is the method's
# trailing (discarded) statement: the field stores are the effect, the ternary
# residual is unobserved. It must build real control flow (If/Proj/Region) so
# each arm's field store is control-dependent and a Region merges the arms --
# and it must NOT leave a dead scope-Phi over the arm values (Phi#9), which
# reached the backend with no repr before the fix.
class Counter {
    field $n :param = 0;
    # (it returns nothing: a sub ending in an if/else is the arm's value, which
    # the walk keeps none of -- refused by name where its code is taken, as
    # here, since branch fail-closed)
    method bump { if ($n < 100) { $n = $n + 5 } else { $n = $n + 1 } return }
    method val  { $n }
    method consumed { my $x = ($n < 100) ? ($n = $n + 5) : ($n = $n + 1); $x }
    # Perl marks the read of a field that is used as an array with the bit that
    # on another op means `stores into its targ`: no field is stored here.
    field $at = [ 3, 4 ];
    method element { my $x = $n ? $at->[ $n - 1 ] : 7; $x }
}

my $renderer = SoN::Render::Text->new();

sub translate_ok ($cv) {
    SoN::OptSuppress::suppress_peep();
    my $graph = SoN::FromOptree->translate($cv);
    SoN::OptSuppress::restore_peep();
    return $graph;
}

sub translate_err ($cv) {
    SoN::OptSuppress::suppress_peep();
    my $err = dies { SoN::FromOptree->translate($cv) };
    SoN::OptSuppress::restore_peep();
    return $err // '';
}

subtest 'a branched field-store method body translates with If/Region and no dead value-Phi' => sub {
    my $graph = translate_ok(\&Counter::bump);
    ok(defined $graph, 'bump translates');
    my $text = $renderer->render($graph);
    like($text, qr/If/,     'has an If node (real control flow, not a pad-rebind merge)');
    like($text, qr/Region/, 'has a Region merging the arms');
    like($text, qr/Assign/, 'has the field-store Assign(s)');

    # The dead scope-Phi regression: before the fix, the TARGMY field write
    # defined the field targ in pad scope, so merge() built a value-Phi over the
    # two arm Add results -- a Phi consumed by nothing, carrying no repr. Assert
    # no Phi merges two Add nodes (the arm residuals). A memory-Phi or a genuine
    # value merge would be fine; a Phi over the arithmetic residuals is the bug.
    for my $node ($graph->nodes->@*) {
        next unless $node->operation eq 'Phi';
        my @arm_ops = map { $_->can('operation') ? $_->operation : '' } $node->inputs->@*;
        my $adds = grep { $_ eq 'Add' } @arm_ops;
        ok($adds < 2, 'no Phi merges two Add residuals (the dead scope-Phi is gone)')
            or diag("Phi merges: @arm_ops");
    }
};

subtest 'the value of a ternary whose arms store a field is what they stored' => sub {
    is(translate_err(\&Counter::consumed), '', 'it is translated');
    my ($phi) = grep { $_->operation eq 'Phi' && !grep { $_->operation ne 'Add' && $_->operation ne 'FieldAccess' } $_->inputs->@* }
        translate_ok(\&Counter::consumed)->nodes->@*;
    ok($phi, 'a Phi merges what each arm stored');
};

subtest 'a ternary whose arm reads an element through a field stores none' => sub {
    is(translate_err(\&Counter::element), '', 'an element of the array a field leads to');
};

done_testing();
