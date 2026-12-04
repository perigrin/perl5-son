# V4 one shape off: what a sub's last statement leaves, by caller context, with and without an early return.
use strict; use warnings;
my @tails = (
  '()', '((), ())', 'e0()', 'return e0()', 'do { () }', 'eval { () }', '(e0(), e0())', '(e0(), "a")', '("a", e0())', '&e0', '&e0()', '$cr->()', '&$cr', 'main->e0', 'e1()',
  '@e', 'my @n', '@e[()]', '(1, 2)[5, 6]', '@e[0 .. -1]', 'grep { 0 } 1, 2', 'map { () } 1, 2', 'sort()', 'reverse()', 'keys %eh', 'values %eh', '%eh', 'splice(@e)',
  '(4, 5, 6)', '@two', '@two[0, 1]', '(@two, @two)', '(@two, @e)', '%one', '(4, 5, 6)[1, 2]', 'x2()', '(x2(), x2())', 'wantarray', 'wantarray ? () : 0', 'wantarray ? (1, 2) : "s"',
  '$x && e0()', '$x || e0()', '$x ? "t" : e0()', '$x ? (1, 2) : e0()', 'e0() if $x', 'e0() unless $x', '"v" if $x', 'unless ($x) { e0() }', 'if ($x) { 1 } else { e0() }', 'if ($x) { (1, 2) } else { () }',
  'for (1) { }', 'while (0) { }', 'my $v = e0()', 'my ($v) = e0()', 'my @v = e0()', '@two = ()', '($x) = ()', 'scalar(e0())', 'scalar(@e)', '(e0())[0]', '[e0()]', '+{e0()}', '"@{[e0()]}"',
  'return', 'return ()', 'return undef', 'return (())', 'return (), ()', 'return @e', 'return (@e, @e)', 'return wantarray ? () : undef', 'undef', '(undef)', '((), undef)', '(undef, ())',
  'do { 1; () }', 'do { e0() }', 'do { e0(); }', 'eval { e0() }', 'eval { return e0() }', 'eval { die "x\n" }', '{ e0() }', '{ ; }', 'local $_ = 1', 'e0(), e0()', 'e0() x 2', '(e0()) x 2', '() x 2',
  'unshift @two, e0()', 'push @two, e0()', 'print ""', '1 for e0()', 'do { e0() } while 0', 'e0() for 1', 'e0() and 1', 'e0() or 1', 'e0() // 1', '!e0()', 'defined(e0())', 'e0(1, 2)',
  'sub { () }->()', 'sub { e0() }->()', 'do { my @q = e0(); @q }', 'do { my @q = e0() }', '(my @q = e0())', '@{[e0()]}', '@{[]}', '@$er', '$er->@*', '@{$eo->{l}}', '(e0())[0, 1]', 'e0(), 1', '(sort { $a <=> $b } e0())', '(reverse e0())',
);
my $pre = 'my @e; my %eh; my @two = (7, 8); my %one = (k => 1); my $er = []; my $eo = {l => []}; sub e0 { () } sub e1 { e0() } sub x2 { (4, 5) } my $cr = \&e0; ';
my @forms = (   # sub body template, T is the tail
  'sub c1 { my $x = shift; return "t" if $x; T }',
  'sub c1 { my $x = shift; T }',
  'sub c1 { my $x = shift; if ($x) { return ("p", "q") } T }',
);
my @calls = (
  'my @a = c1(0); print scalar(@a), ":", join(",", map { $_ // "u" } @a), "\n";',
  'my $s = c1(0); print defined $s ? "d:$s" : "u", "\n";',
  'my $n = () = c1(0); print "$n\n";',
  'print "[", join(",", map { $_ // "u" } c1(0), c1(1)), "]\n";',
  'print c1(0) ? "T" : "F", "\n";',
);
for my $t (@tails) {
    for my $f (@forms) {
        (my $b = $f) =~ s/T/$t/;
        # one call form per (tail, form) would be thin; all six would be huge: take three by rotation
        for my $c (@calls) { print "$pre$b $c\n" }
    }
}
