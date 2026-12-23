# ABOUTME: SoN::MOP::Class->construct_instance is perl's construction protocol, the same as
# ABOUTME: Chalk::MOP's: root class first, fields in order (param or initializer), ADJUST, then extras.
use 5.42.0;
use utf8;
use Test::More;
use experimental 'class';
no warnings 'experimental::class';
use SoN::MOP;
use SoN::MOP::Phaser::FieldInit;

# A visitor that writes down each step; a refusal dies with its reason.
class Recorder {
    field @steps;
    method steps () { [@steps] }
    method field_param_or_init ($f) { push @steps, 'param-or-init ' . $f->name }
    method field_param_or_die ($f)  { push @steps, 'param-or-die ' . $f->name }
    method field_init ($f)          { push @steps, 'init ' . $f->name }
    method field_empty ($f)         { push @steps, 'empty ' . $f->name }
    method adjust ($blk, $i)        { push @steps, 'adjust ' . $blk->class->name . " $i" }
    method no_other_params ()       { push @steps, 'no other params' }
    method init_fields ($k)         { push @steps, 'init fields ' . $k->name }
    method refuse ($why)            { die "refused: $why\n" }
}

sub steps ($cls) { my $r = Recorder->new; $cls->construct_instance($r); $r->steps }
sub setup ($cls) { my $r = Recorder->new; $cls->initialize_fields($r); $r->steps }
sub init () { SoN::MOP::Phaser::FieldInit->new }

my $mop  = SoN::MOP->new;
my $base = $mop->declare_class('Base', is_class => 1);
$base->declare_field('$id', sigil => '$', param_name => 'id');
$base->declare_adjust;
my $k = $mop->declare_class('K', is_class => 1, parent_name => 'Base');
$k->declare_field('$a', sigil => '$', param_name => 'a', initializer => init());
$k->declare_field('$b', sigil => '$', initializer => init());
$k->declare_field('@l', sigil => '@');
$k->declare_adjust;
$k->declare_adjust;

is_deeply steps($k), [
    'init fields K', 'adjust Base 0', 'adjust K 0', 'adjust K 1', 'no other params',
], 'every field set, then each ADJUST from the root class; extras checked last';

is_deeply setup($k), [ 'init fields Base', 'param-or-init $a', 'init $b', 'empty @l' ],
    'a class sets its parent\'s fields, then its own';
is_deeply setup($base), [ 'param-or-die $id' ], 'a root class sets its own';

my $u = $mop->declare_class('U', is_class => 1);
$u->declare_field('$x', sigil => '$', default_unmodeled => 1);
like eval { setup($u) } // $@, qr/refused: .*not model/, 'a default the producer cannot model: refused';

my $o = $mop->declare_class('O', is_class => 1, parent_name => 'Nowhere');
like eval { steps($o) } // $@, qr/refused: .*:isa/, 'an :isa of a class not here: refused';

ok $k->is_feature_class, 'a class of the class feature knows it';
ok !$mop->declare_class('P')->is_feature_class, 'a plain package is not one';

done_testing;
