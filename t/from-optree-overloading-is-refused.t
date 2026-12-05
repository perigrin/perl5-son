# ABOUTME: A program whose overloading names a method (`use overload '+' => "add"`) is refused
# ABOUTME: by name: the wire has no word for it; a code handler (Math::BigInt's) is not.

use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub producer_stderr ($src) {
    my $f = "$dir/g." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    qx($^X -Ilib -MO=-q,SoN,json $f 2>$dir/err >/dev/null);
    open my $e, '<', "$dir/err" or return ''; local $/; return <$e> =~ s/^\S+ syntax OK\n//mr;
}

# Audit 8 R25: `V->new + 1` added the object's address; `.` gave V=HASH(0x...).
for my $src (
    q{package V; use overload '+' => "add"; sub add { "V::add" } sub new { bless {}, shift } package main; print V->new + 1, "\n";},
    q{package V; use overload '""' => "str"; sub str { "S" } sub new { bless {}, shift } package main; print V->new . "", "\n";},
) {
    like producer_stderr($src), qr/GAP: operator overloading \(use overload in V\)/, "refused by name: $src";
}

# A code handler (a module's, as Math::BigInt's) is not this refusal's.
unlike producer_stderr(q{package V; use overload '+' => sub { 1 }; sub new { bless {}, shift } package main; print "x\n";}),
    qr/GAP: operator overloading/, 'a code handler: not refused here';

# `use overload;` with no operator overloads nothing.
is producer_stderr(q{use overload; print defined &overload::StrVal ? "sv\n" : "no\n";}), '', 'use overload alone: no refusal';

done_testing;
