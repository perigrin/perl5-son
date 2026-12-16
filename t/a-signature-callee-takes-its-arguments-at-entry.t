# ABOUTME: A call whose callee reads @_ only before it stores or calls anything (a signature) is lowered:
# ABOUTME: the callee takes each argument's value at entry, so only a later argument's store can reach it.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

# FOUND COMPILING CHALK'S lib/: 49 subs were refused as "a call's argument perl
# hands on as an SV ... is read when the callee reads @_" -- Actions::BareKey's
# `_make_const($factory, $t =~ s/...//r)`, whose callee is a signature sub. A
# signature copies @_ into its parameters as the sub starts, before anything it
# runs can store the caller's variable. A sub reading $_[0] after a store still
# sees the store through the alias: that stays refused.

my $dir = tempdir( CLEANUP => 1 );
sub refusal ($src) {
    my $f = "$dir/g" . int( rand 1e9 ) . '.pl';
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $json = qx($^X -Ilib -MO=-q,SoN,json,partial $f 2>$dir/err);
    return "DID NOT COMPILE" unless $json =~ /"methods"/;
    my $err = do { open my $e, '<', "$dir/err" or die; local $/; <$e> };
    return $err =~ /skipped \S+: (GAP: a call's argument perl hands on as an SV.*)/ ? $1 : '';
}

my $bare = <<'P';
use v5.42.0; use experimental 'class';
class F { method make(%a) { "[$a{value}]" } }
class A { field $factory = F->new;
  my sub _make_const($factory, $value) { return $factory->make(value => $value) }
  method BareKey($t) { return _make_const($factory, ($t // '') =~ s/^\s+|\s+$//gr) } }
print A->new->BareKey("  hi "), "\n";
P
is refusal($bare), '', 'a signature callee given an s///r: lowered';

my $sig = <<'P';
use v5.42.0;
our $g = "a";
sub f ($x) { $g = "z"; return $x }
print f($g // "d"), "\n";
P
is refusal($sig), '', 'a signature callee storing the variable after entry: lowered (perl prints a)';

my $argv = <<'P';
use v5.42.0;
our $g = "a";
sub h { $g = "z"; return $_[0] }
print h($g // "d"), "\n";
P
like refusal($argv), qr/hands on as an SV/, 'a callee reading $_[0] after a store: still refused (perl prints z)';

my $elem = <<'P';
use v5.42.0;
my $h = { k => "a" };
sub f ($x) { $h->{k} = "z"; return $x }
print f($h->{k} // "d"), "\n";
P
is refusal($elem), '', 'an element handed to a signature callee that stores it: lowered (perl prints a)';

my $later = <<'P';
use v5.42.0;
our $g = "a";
sub f ($x, $y) { return "$x$y" }
print f($g // "d", $g = "q"), "\n";
P
isnt refusal($later) =~ /\ADID NOT/ ? 1 : 0, 1, 'a later argument storing it: compiles';
like do { my $f = "$dir/l.pl"; open my $fh, ">", $f or die; print $fh $later; close $fh; scalar qx($^X -Ilib -MO=-q,SoN,json $f 2>&1 >/dev/null) }, qr/GAP/, 'a later argument storing it: still refused by name (perl prints qq)';

my $ctor = <<'P';
use v5.42.0; use experimental 'class';
class C { field $r :param :reader = 0; }
class X { field $q = 1;
  method e(%o) { return C->new(r => (exists $o{r} ? $o{r} : $q)) } }
print X->new->e(r => 5)->r, X->new->e->r, "\n";
P
is refusal($ctor), '', 'a feature class constructor: lowered (perl prints 51)';

my $mixed = <<'P';
use v5.42.0; no warnings;
our $g = "a";
sub h ($y) { $g = "z"; return "@_" }
print h($g // "d"), "\n";
P
like refusal($mixed), qr/hands on as an SV/, 'a signature callee that also reads @_ whole after a store: still refused (perl prints z)';

# FOUND SELF-HOSTING chalk's t/ (61 files): AuditProbe's `_one_line($1)`, a
# signature callee that runs s/// -- its parameter holds $1's value before its
# own match runs, so the callee's match cannot reach it. A later argument's
# match still can.
my $capture = <<'P';
use v5.42.0;
sub one ($s) { $s =~ s/\s+/ /g; return $s }
print one($1), "\n" if "x: a  b" =~ /x: (.*)/;
P
is refusal($capture), '', 'a capture variable handed to a signature callee that matches: lowered (perl prints "a b")';

my $capture_later = <<'P';
use v5.42.0;
sub two ($s, $t) { return "$s$t" }
print two($1, ("q" =~ /(q)/ ? "y" : "n")), "\n" if "x: a" =~ /x: (.*)/;
P
like do { my $f = "$dir/cl.pl"; open my $fh, ">", $f or die; print $fh $capture_later; close $fh; scalar qx($^X -Ilib -MO=-q,SoN,json $f 2>&1 >/dev/null) }, qr/GAP: a (?:call's argument|list item) perl hands on as an SV/, '...but a later argument\'s match: still refused (perl prints qy)';

done_testing;
