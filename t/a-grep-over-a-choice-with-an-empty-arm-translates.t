# ABOUTME: a grep over `$c ? $x->m : ()` in a loop translates: perl drops the
# ABOUTME: empty arm from the optree, and the walk for handed-on SVs met no op.

use v5.42.0;
use Test2::V0;
use SoN::FromOptree;

# FOUND SELF-HOSTING (graph-no-body-stmts.t): Chalk::IR::Graph::component's
# `push @q, grep { blessed($_) } ( ..., ($n->can('mem_in') ? $n->mem_in : ()) )`
# died "Can't call method "name" on an undefined value" in _handed_on_leaves;
# the sub was left off the wire and chalk refused it as having no Return.
package G {
    use Scalar::Util qw(blessed);
    sub component ($nodes) {
        my @q = $nodes->@*;
        my $c = 0;
        while ( defined( my $n = shift @q ) ) {
            $c++;
            push @q, grep { blessed($_) } ( ( $n->can('mem_in') ? $n->mem_in : () ) );
        }
        return $c;
    }
}

my $g = eval { SoN::FromOptree->translate( \&G::component ) };
ok( $g, 'translates' ) or diag $@;

done_testing;
