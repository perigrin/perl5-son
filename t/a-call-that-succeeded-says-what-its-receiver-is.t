# ABOUTME: A method call that returned says its receiver has that method: a later call on the same value
# ABOUTME: reaches only the classes that have both, on every path that passed the first.
use v5.42;
use Test::More;
require "./t/lib/Reaches.pl";

my $CLASSES = 'class Node { method shape { 1 } method value { 2 } } class Add :isa(Node) { method value { 3 } } '
    . 'class Str { method value { 4 } method len { 5 } } ';
my ( $ALL, $NODES ) = ( 'value: Add::value Node::value Str::value', 'value: Add::value Node::value' );

for my $row (
    [ '$n->shape; return $n->value',                      $NODES, 'after a call only a Node has' ],
    [ 'my $k = $n->shape + 1; return $n->value + $k',     $NODES, '... for its value' ],
    [ 'if ($n->shape) { return $n->value } return 0',     $NODES, '... that was the test' ],
    [ 'return $n->shape || $n->value',                    $NODES, '... before an ||' ],
    [ '$n->shape; for my $i (1 .. 3) { print $n->value } return 1', $NODES, '... before a loop' ],
    [ 'while ($n->shape) { $n = $m } return $n->value',   $NODES, '... that a loop ends on' ],
    [ '$n->shape; print 1 if $m; return $n->value',       $NODES, '... past a branch' ],

    [ '$n->shape; $n->len; return $n->value',             'value:', 'after two no class has both of' ],
    [ '$n->shape if $m; return $n->value',                $ALL, 'on one path only' ],
    [ '$m && $n->shape; return $n->value',                $ALL, '... behind an &&' ],
    [ 'my $k = $m ? $n->shape : 0; return $n->value + $k', $ALL, '... in an arm of ?:' ],
    [ 'my $k = $m // $n->shape; return $n->value',        $ALL, '... behind a //' ],
    [ 'my @k = map { $n->shape } @$m; return $n->value',  $ALL, '... in a map, which may run none' ],
    [ 'for my $i (@$m) { $n->shape } return $n->value',   $ALL, '... in a loop, which may run none' ],
    [ 'my $v = $n->value; $n->shape; return $v',          $ALL, 'before it' ],
    [ 'eval { $n->shape }; return $n->value',             $ALL, 'in an eval, which may have caught its death' ],
    [ 'try { $n->shape } catch ($e) { } return $n->value', $ALL, '... or a try' ],
    [ '$n->shape; $n = $m; return $n->value',             $ALL, 'on another value' ],
    [ 'my $r = \$n; $n->shape; $$r = $m; return $n->value', $ALL, '... stored by reference' ],
    [ 'my $c = sub { $n = $m }; $n->shape; $c->(); return $n->value', $ALL, '... or by a closure' ],
    [ '$m->shape; return $n->value',                      $ALL, "of another variable" ],
    [ 'eval { $n->shape; print $n->value }; return 1',    $ALL, 'on a variable an eval may leave changed, which each call reads anew' ],
    [ 'our $g = $n; $g->shape; $g = $m; return $g->value', $ALL, 'on a global stored since' ],
    [ 'our $g = $n; $g->shape; h(); return $g->value',    $ALL, '... by a sub' ],
    [ 'my @l = ($n); $l[0]->shape; $l[0] = $m; return $l[0]->value', $ALL, 'on an element stored since' ],
    [ 'my %l = (a => $n); $l{a}->shape; h(\%l); return $l{a}->value', $ALL, '... by a sub' ],
    [ 'state $s = $n; $s->shape; $s = $m; return $s->value', $ALL, 'on a state variable stored since' ],
    [ 'my $c = sub { $n->shape; $n = $m; return $n->value }; return $c->()', $ALL, 'on a captured variable stored since' ],
    [ 'my $c = sub { $n->shape; h(); return $n->value }; return $c->()', $ALL, '... by a sub' ],
    [ '$n->shape; h($n); return $n->value',               $ALL, 'on a variable a sub was handed since' ],
  )
{
    my ( $body, $want, $why ) = @$row;
    reaches( "$CLASSES sub h { \$_[0] = 1; our \$g = 1 } sub f (\$n, \$m) { $body } print f(Node->new, 0);", $want, $why );
}
reaches( "$CLASSES package P { sub shape { 1 } } sub f (\$n) { \$n->shape; return \$n->value } print f(Node->new);", $ALL,
    "one that some package has as a sub, which a class's name may call" );

for my $row (
    [ '$k->shape; $k = Str->new; return $k->value', 'on a field stored since' ],
    [ '$k->shape; $self->set; return $k->value',    '... by another method' ],
  )
{
    my ( $body, $why ) = @$row;
    reaches( "$CLASSES class H { field \$k = Node->new; method set { \$k = Str->new } method go { $body } } print H->new->go;", $ALL, $why );
}

done_testing;
