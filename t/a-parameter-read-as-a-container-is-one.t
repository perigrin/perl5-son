# ABOUTME: `$_[0]{k}`, read, makes a hash of the caller's undef variable: the callee stores it, the caller reads it after.
# ABOUTME: No method does (its invocant is never undef), and nothing read through the variable before it moves.
use 5.42.0;
use utf8;
use Test::More;
use File::Temp ();
use lib 'lib';
use SoN::MOP::Type ();
use Sereal::Decoder ();

my $dir = File::Temp->newdir;
my sub wire_of ($text) {
    open my $h, '>', "$dir/p.pl" or die "$dir/p.pl: $!";
    say $h "use v5.42;\n$text";
    close $h;
    my $wire = qx($^X -Ilib -MO=-q,SoN,sereal $dir/p.pl 2>$dir/err);
    return length $wire ? Sereal::Decoder->new->decode($wire) : undef;
}
my sub nodes ( $wire, $name, $op ) { return grep { $_->{op} eq $op } $wire->{methods}{$name}{nodes}->@* }

my $wire = wire_of('sub f { return $_[0]{k} } my $u; f($u); say ref $u;');
ok $wire, 'it translates';
is scalar( nodes( $wire, 'main::f', 'Assign' ) ), 1, 'the callee stores the hash it makes';
is scalar( nodes( $wire, 'main::f', 'Defined' ) ), 1, '... where the variable is undef';
ok scalar( grep { defined $_->{mem_in} && ( $_->{fields}{symbol} // '' ) eq 'u' } nodes( $wire, 'main::__PROGRAM__', 'LexicalAccess' ) ),
    'the caller reads its variable after the call';

ok wire_of('package K { sub new { bless { v => 1 }, $_[0] } sub v { $_[0]{v} } } my $o = K->new; print $o->v, $o->{v}, $o->v;'),
    'an accessor called as a method stores nothing';
ok wire_of('sub v { $_[0]{v} } my $o = { v => 1 }; print $o->{v}, v($o), $o->{v};'),
    'an element read through the variable first is still that element';

# (only where some call may pass a variable that is undef)
my $given = wire_of('sub g { return $_[0]{k} } say g( { k => 1 } ); package K { sub new { bless { v => 1 }, $_[0] } sub v { $_[0]{v} } } say K->new->v;');
is scalar( nodes( $given, $_, 'Assign' ) ), 0, "$_ stores nothing: no call passes it an undef variable" for 'main::g', 'K::v';

# (a method `can` is asked for: its code may be called with anything, unless the answer is only tested)
for my $c ( [ 'next if !$o->can(q{v});', 0 ], [ 'next unless defined $o && $o->can(q{v});', 0 ], [ '$o->can(q{v}) ? say 1 : say 2;', 0 ],
    [ 'my $v = $o->can(q{v});', 1 ], [ 'my $v = $o->can(q{v}) || 1;', 1 ], [ 'my $v = 1 && $o->can(q{v});', 1 ] ) {
    my $w = wire_of("package K { sub new { bless { v => 1 }, \$_[0] } sub v { \$_[0]{v} } } my \$o = K->new; for my \$i (1, 2) { $c->[0] say \$o->v }");
    is scalar( nodes( $w, 'K::v', 'Assign' ) ), $c->[1], "$c->[0] " . ( $c->[1] ? 'takes its code' : 'only asks' );
}

done_testing;
