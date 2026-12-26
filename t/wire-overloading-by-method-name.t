# ABOUTME: Overloading by method name (`use overload '+' => "add"`): the class's table rides on the
# ABOUTME: wire and `+ - *` of what may be an object is overload_binop; other keys are refused by name.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub produce ($src) {
    my $f = "$dir/g." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $json = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$dir/err);
    open my $e, '<', "$dir/err" or die $!; local $/;
    return ( ( length $json ? Sereal::Decoder->new->decode($json) : undef ), <$e> =~ s/^\S+ syntax OK\n//mr );
}

# Audit 8 R25: `V->new + 1` added the object's address; `.` gave V=HASH(0x...).
{
    my ( $w, $err ) = produce(q{package V; use overload '+' => "add", '""' => "str"; sub add { "V::add" } sub str { "S" } sub new { bless {}, shift } package W; our @ISA = "V"; package main; print W->new + 1, "\n";});
    unlike $err, qr/GAP/, 'a name handler: not refused';
    is $w->{classes}{V}{overloads}, { '+' => 'add', '""' => 'str' }, "the class's table on the wire";
    ok !exists $w->{classes}{W}{overloads}, '... its own only (W inherits it)';
    my @n = $w->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    my %by = map { $_->{id} => $_ } @n;
    my ($c) = grep { $_->{op} eq 'Call' && ( $_->{fields}{name} // '' ) eq 'overload_binop' } @n;
    ok $c, '`+` of an object is overload_binop' or last;
    is $by{ $c->{inputs}[0] }{fields}{value}, '+', '... its key first';
    ok defined $c->{control_in}, '... pinned (it may call a method)';
    ok !( grep { $_->{op} eq 'Add' } @n ), '... and no Add';
}
# `+` of a number (an Int stamp) in the same program stays an Add.
{
    my ( $w ) = produce(q{package V; use overload '+' => "add"; sub add { 1 } package main; my $x = length($ENV{N} // "a"); print $x + 2, "\n";});
    my @n = $w->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    ok !( grep { $_->{op} eq 'Call' && ( $_->{fields}{name} // '' ) eq 'overload_binop' } @n ), 'of a number: an Add';
}
# A name handler for a key not lowered, or fallback => 0: refused by name.
for my $src (
    q{package V; use overload '.' => "cat"; sub cat { "c" } sub new { bless {}, shift } package main; print V->new . "", "\n";},
    q{package V; use overload '==' => "eq"; sub eq { 1 } sub new { bless {}, shift } package main; print V->new == 1, "\n";},
    q{package V; use overload '+' => "add", fallback => 0; sub add { 1 } sub new { bless {}, shift } package main; print V->new + 1, "\n";},
) {
    my ( undef, $err ) = produce($src);
    like $err, qr/GAP: operator overloading .*in V/, "refused by name: $src";
}
# fallback => 1 rides with the table; with none, a string comparison of what
# may be an object is refused (perl dies where no handler is found).
{
    my ( $w, $err ) = produce(q{package V; use overload '""' => "str", fallback => 1; sub str { "S" } sub new { bless {}, shift } package main; print V->new eq "S" ? "y" : "n", "\n";});
    unlike $err, qr/GAP/, 'fallback => 1: eq not refused';
    ok $w->{classes}{V}{overload_fallback}, '... and on the wire';
    ( undef, $err ) = produce(q{package V; use overload '""' => "str"; sub str { "S" } sub new { bless {}, shift } package main; print V->new eq "S" ? "y" : "n", "\n";});
    like $err, qr/GAP: `seq` of what may be an object/, 'no fallback: eq refused';
}
# A code handler (a module's, as Math::BigInt's) is not this record's.
{
    my ( undef, $err ) = produce(q{package V; use overload '+' => sub { 1 }; sub new { bless {}, shift } package main; print "x\n";});
    unlike $err, qr/GAP: operator overloading/, 'a code handler: not refused here';
}
# `use overload;` with no operator overloads nothing.
is( ( produce(q{use overload; print defined &overload::StrVal ? "sv\n" : "no\n";}) )[1], '', 'use overload alone: no refusal' );

done_testing;
