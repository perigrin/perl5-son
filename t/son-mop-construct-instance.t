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
    method refuse ($why)            { die "refused: $why\n" }
}

sub steps ($cls) { my $r = Recorder->new; $cls->construct_instance($r); $r->steps }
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
    'param-or-die $id', 'adjust Base 0',
    'param-or-init $a', 'init $b', 'empty @l', 'adjust K 0', 'adjust K 1',
    'no other params',
], 'root class first: its fields, then its ADJUST; extras checked last';

my $u = $mop->declare_class('U', is_class => 1);
$u->declare_field('$x', sigil => '$', default_unmodeled => 1);
like eval { steps($u) } // $@, qr/refused: .*not model/, 'a default the producer cannot model: refused';

my $o = $mop->declare_class('O', is_class => 1, parent_name => 'Nowhere');
like eval { steps($o) } // $@, qr/refused: .*:isa/, 'an :isa of a class not here: refused';

ok $k->is_feature_class, 'a class of the class feature knows it';
ok !$mop->declare_class('P')->is_feature_class, 'a plain package is not one';

done_testing;
