# V2 one shape off: a store to a variable that is also the callee's argument, in every kind of callee.
use strict; use warnings;
my @stores = (  # [prelude, variable passed, store]
  ['my $x = 1;', '$x', 'undef $x'], ['my $x = 1;', '$x', 'undef($x)'], ['my $x = 1;', '$x', '$x = undef'], ['my $x = 1;', '$x', '$x = 9'], ['my $x = 1;', '$x', '$x++'],
  ['my $x = 1;', '$x', '$x .= "a"'], ['my $x = "ab";', '$x', 'chop $x'], ['my $x = "a\n";', '$x', 'chomp $x'], ['my $x = "ab";', '$x', '$x =~ s/a/z/'], ['my $x = "ab";', '$x', '$x =~ tr/a/z/'],
  ['my $x = 1;', '$x', '($x) = (9)'], ['my $x = 1; my $y = 2;', '$x', '($x, $y) = ($y, $x)'], ['my $x = "ab";', '$x', 'substr($x, 0, 1) = "z"'], ['my $x = "ab";', '$x', 'substr($x, 0, 1, "z")'],
  ['my $x = 1;', '$x', '$x ||= 9; $x &&= 8'], ['my $x; my $u;', '$x', '$x //= 9'], ['my $x = 1;', '$x', '$x x= 3'], ['my $x = 1;', '$x', '$x **= 2; $x <<= 1'], ['my $x = "ab";', '$x', 'pos($x) = 1'],
  ['my $x = 1; my $rx = \$x;', '$x', '$$rx = 9'], ['my $x = 1; my $rx = \$x;', '$x', 'undef $$rx'], ['my $x = 1; my $rx = \$x;', '$$rx', 'undef $x'], ['my $x = 1;', '$x', 'for my $e ($x) { $e = 9 }'], ['my $x = 1;', '$x', '$_ = 9 for $x'],
  ['my $x = 1;', '$x', 'my $q = \$x; $$q = 9'], ['my $x = 1;', '$x', 'sub { $x = 9 }->()'], ['my $x = 1; sub st { $x = 9 }', '$x', 'st()'], ['my $x = 1; sub st { undef $x }', '$x', 'st()'], ['my $x = 1; sub st { $_[0] = 9 }', '$x', 'st($x)'],
  ['our $x = 1;', '$x', 'undef $x'], ['our $x = 1;', '$x', 'local $x'], ['our $x = 1;', '$x', 'local $x = 9'], ['our $x = 1;', '$x', '$main::x = 9'], ['our $x = 1;', '$x', '${"x"} = 9'],
  ['my @x = (1, 2);', '$x[0]', 'undef $x[0]'], ['my @x = (1, 2);', '$x[0]', '$x[0] = 9'], ['my @x = (1, 2);', '$x[0]', '@x[0, 1] = (8, 9)'], ['my @x = (1, 2);', '$x[0]', '$_++ for @x'],
  ['my @x = (1, 2);', '$x[-1]', '$x[1] = 9'], ['my @x = (1, 2);', '@x', 'undef $x[0]'], ['my @x = (1, 2);', '@x', '$x[1] = 9'], ['my @x = (1, 2);', '@x[0, 1]', '$x[1] = 9'], ['my @x = (1, 2);', '@x', 'push @x, 3'], ['my @x = (1, 2);', '@x', 'unshift @x, 0'],
  ['my %x = (k => 1);', '$x{k}', 'undef $x{k}'], ['my %x = (k => 1);', '$x{k}', '$x{k} = 9'], ['my %x = (k => 1);', '$x{k}', '$x{j} = 5'], ['my %x = (k => 1);', '$x{k}', '$_++ for values %x'], ['my %x = (k => 1);', 'values %x', '$x{k} = 9'], ['my %x = (k => 1);', '@x{"k"}', '$x{k} = 9'],
  ['my $x = [1, 2];', '$x->[0]', 'undef $x->[0]'], ['my $x = [1, 2];', '$x->[0]', '$x->[0] = 9'], ['my $x = [1, 2];', '@$x', '$x->[0] = 9'], ['my $x = [1, 2];', '$x', '$x = [9]'], ['my $x = [1, 2];', '$x', 'undef $x'], ['my $x = {k => 1};', '$x->{k}', '$x->{k} = 9'],
  ['my $x = {k => 1};', '$x->{k}', 'undef $x->{k}'], ['my $x = {k => [1]};', '$x->{k}[0]', '$x->{k}[0] = 9'], ['my $x = {k => [1]};', '@{$x->{k}}', '$x->{k}[0] = 9'], ['my $x = 1;', '$x', '{ local $_ = 5; $x = $_ }'], ['my $x = 1;', '$x', 'eval { $x = 9; die "d\n" }'],
  ['my $x = 1;', '$x', 'if ($x) { undef $x }'], ['my $x = 1;', '$x', 'undef $x for 1'], ['my $x = 1;', '$x', 'my $i = 0; while ($i++ < 1) { undef $x }'], ['my $x = 1;', '$x', '$x = $x + 1 for 1 .. 3'], ['my $x = 1;', '$x', 'undef $x if @_ > 0'],
);
my @callees = (
  'my $g = sub { STORE; join ",", map { $_ // "u" } @_ }; print $g->(VAR), "\n";',
  'sub g { STORE; join ",", map { $_ // "u" } @_ } print g(VAR), "\n";',
  'my $g = sub { STORE; my @c = @_; join ",", map { $_ // "u" } @c }; print $g->(VAR), "\n";',
  'my $g = sub { my $v = \$_[0]; STORE; $$v // "u" }; print $g->(VAR), "\n";',
  'my $g = sub { STORE; $_[0] // "u" }; print $g->(VAR), "\n";',
  'my $g = sub { STORE; my $v = shift; $v // "u" }; print $g->(VAR), "\n";',
  'my $g = sub { my $b = $_[0] // "u"; STORE; $b . "," . ($_[0] // "u") }; print $g->(VAR), "\n";',
  'print join(",", map { STORE; $_ // "u" } VAR), "\n";',
  'print join(",", grep { STORE; 1 } VAR), "\n";',
  'for (VAR) { STORE; print $_ // "u", "\n" }',
  'for my $e (VAR) { STORE; print $e // "u", "\n" }',
  'package O { sub m { shift; STORE; join ",", map { $_ // "u" } @_ } } print O->m(VAR), "\n";',
  'my $g = sub { my $h = sub { STORE }; $h->(); join ",", map { $_ // "u" } @_ }; print $g->(VAR), "\n";',
  'sub g { &h; join ",", map { $_ // "u" } @_ } sub h { STORE } print g(VAR), "\n";',
);
for my $s (@stores) {
    my ($pre, $var, $st) = @$s;
    for my $c (@callees) {
        my $b = $c; $b =~ s/STORE/$st/g; $b =~ s/VAR/$var/g;
        # a package block cannot see file `my` subs by name the same way; keep it anyway, perl decides
        print "$pre $b\n";
    }
}
