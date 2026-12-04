# The alias generator: an operand expression handed to something that writes through it.
use strict; use warnings;
my $pre = q{my $x = 1; my $y = 2; my @a = (1, 2, 3); my %h = (a => 1, b => 2); my $r = [1, 2]; my $s = \$x; our $g = 4; our @ga = (5, 6); my $c = 1; my $o = {f => 1, l => [1, 2]}; sub rx { $x } sub lv :lvalue { $x } };
my $post = q{ print join(",", $x, $y, "@a", (map { "$_=$h{$_}" } sort keys %h), "@$r", $g, "@ga", $o->{f}, "@{$o->{l}}"), "\n";};
my @ops = (
    '$x', '@a', '@a[0, 1]', '$a[0]', '$a[-1]', '$a[$#a]', '@a[1 .. $#a]', 'values %h', '@h{qw(a b)}', '%h', '$h{a}',
    'grep { 1 } @a', 'grep { $_ > 1 } @a', 'sort @a', 'sort { $b <=> $a } @a', 'reverse @a', 'map { $_ } @a', 'map { ($_) } @a',
    '(@a)[0, 1]', '($x, $y)', '($x, $y)[1]', '$c ? $x : $y', '$c ? @a : ()', '$x // $y', '$x || $y', '$x && $y', 'do { $x }', 'do { @a }',
    '($x)[0]', '(($x))', 'scalar($x)', '$$s', '@$r', '$r->[0]', '@$r[0, 1]', '$r->@*', '@{[@a]}', 'my $z = $x', '$x = 5', '($x, $y) = (7, 8)',
    '@a = (7, 8)', '++$x', '$x++', '$x .= "a"', '$x += 1', '$x =~ s/z//r', '$x =~ s/1/5/r', '$x =~ tr/a/b/r', '"$x"', '$x . ""', '$x + 0',
    '-$x', 'lc $x', 'substr($x, 0, 1)', 'rx()', 'lv()', 'shift @a', 'pop @a', '%h{a}', 'keys %h', 'splice(@a, 0, 1)',
    '$o->{f}', '@{$o->{l}}', '$o->{l}[0]', '$o->{l}->@[0, 1]', '1 .. 3', '(1, 2, 3)', '"a"', '$g', '@ga', '$ga[0]', 'local $g', 'local $g = 7',
    '@a, $x', '$x, @a', '(@a, @$r)', '$x x 2', '($x) x 2', '(@a) x 2', '@a[0, 0]', '$x, $x', '\$x', '${\$x}', '@{\@a}', '$#a', '$#{$r}', 'each %h',
    'my ($p, $q) = @a', 'my @b = @a', '(my $t = $x) =~ s/1/2/', '$x = $y', '$x ||= 9', '$x //= 9', '$y &&= 9', 'chomp(my $w = $x)', 'wantarray',
    'delete $h{a}', 'delete @h{qw(a b)}', 'exists $h{a}', 'defined $x', 'ref $r', 'scalar(@a)', '"@a"', 'join("", @a)', 'undef', '()',
);
my @cons = (
    '$_++ for OP;',
    '$_ .= "!" for OP;',
    'for my $e (OP) { $e = 0 }',
    'my @m = map { $_ *= 2 } OP;',
    'my @m = grep { $_++ } OP;',
    'sub inc { $_++ for @_ } inc(OP);',
    'sub set { return unless @_; $_[0] = 9 } set(OP);',
    'sub last_ { return unless @_; $_[-1] = 7 } last_(OP);',
    's/1/X/ for OP;',
    'sub { return unless @_; $_[0]++ }->(OP);',
    'for (OP) { $_ = 3; last }',
    'my @m = map { $_ } OP; $_++ for @m;',
    'for (OP) { $x = 6; $a[0] = 6; print "[$_]" }',
    'sub sh { my $v = shift; $v = 0; return unless @_; $_[0] = 8 } sh(OP);',
    'my $cr = sub { for (@_) { $_ = "k" } }; $cr->(OP);',
    'print "[", join(",", map { $_ // "u" } OP), "]"; $_++ for OP;',
);
for my $op (@ops) {
    for my $c (@cons) {
        (my $b = $c) =~ s/OP/$op/g;
        print "$pre$b$post\n";
    }
}
