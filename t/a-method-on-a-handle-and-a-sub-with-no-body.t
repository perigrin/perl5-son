# ABOUTME: `STDOUT->say(...)` is a print to that handle: perl looks for the handle of that name before the class.
# ABOUTME: `sub m;`, declared with no body, is a sub that dies as perl does, and hides a parent's.
use 5.42.0;
use utf8;
use Test::More;
use File::Temp ();
use lib 'lib';
use SoN::MOP::Type ();
use Sereal::Decoder ();

my $dir = File::Temp->newdir;
my sub methods_of ($text) {
    open my $h, '>', "$dir/p.pl" or die "$dir/p.pl: $!";
    say $h "use v5.42;\n$text";
    close $h;
    my $wire = qx($^X -Ilib -MO=-q,SoN,sereal $dir/p.pl 2>$dir/err);
    return length $wire ? Sereal::Decoder->new->decode($wire)->{methods} : {};
}
my sub nodes ( $methods, $name, $op ) { return grep { $_->{op} eq $op } $methods->{$name}{nodes}->@* }
my sub handles ($methods) { return join ' ', sort map { $_->{fields}{value} } grep { ( $_->{fields}{const_type} // '' ) eq 'glob' } nodes( $methods, 'main::__PROGRAM__', 'Constant' ) }

my $io = methods_of('STDOUT->say("a"); STDERR->print("b"); STDOUT->printf("%d", 5); STDERR->autoflush(1);');
is scalar( nodes( $io, 'main::__PROGRAM__', 'Print' ) ), 2, 'say and print are a Print each';
is handles($io), 'STDERR STDOUT', '... to the handle, not to a string';
is join( ' ', map { $_->{fields}{name} } nodes( $io, 'main::__PROGRAM__', 'Call' ) ), 'prtf autoflush', 'printf is the builtin, autoflush a method';
is handles( methods_of('package STDX { sub say { 1 } } STDX->say;') ), '', 'a class of no handle\'s name is a class';

my $declared = methods_of('package Top { sub m { 1 } } package Lazy { our @ISA = "Top"; sub m; } eval { Lazy->m }; sub gone; eval { gone() };');
ok $declared->{'Lazy::m'}, 'a method with no body is one of its class';
like join( '|', map { $_->{fields}{value} // '' } nodes( $declared, 'Lazy::m', 'Constant' ) ), qr/Undefined subroutine &Lazy::m called at /, '... that dies as perl does';
ok $declared->{'main::gone'}, 'and so is a sub';

my $auto = methods_of('package A { sub m; our $AUTOLOAD; sub AUTOLOAD { 2 } } A->m;');
ok !$auto->{'A::m'}, 'none where perl calls an AUTOLOAD instead';

my $later = methods_of('sub late; { no strict "refs"; *late = sub { 3 } } late();');
ok $later && !$later->{'main::late'}, 'nor for one whose glob is given a sub';

done_testing;
