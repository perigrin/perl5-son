# V7 one shape off: every dereference of every wrong kind of value, in and out of eval, strict and not;
# and autovivification: which reads make the container.
use strict; use warnings;
my @vals = (['{a => 1}', 'H'], ['[1, 2]', 'A'], ['\"s"', 'S'], ['sub { 7 }', 'C'], ['undef', 'U'], ['"name"', 'N'], ['5', 'I'], ['\\[1]', 'R'], ['bless([1], "K")', 'O'], ['qr/x/', 'Q']);
my @derefs = (
  'my @c = @$n[0, 1]', 'my @c = @$n{"a", "b"}', 'my %c = %$n[0, 1]', 'my %c = %$n{"a"}', 'my @c = $n->@[0]', 'my @c = $n->@{"a"}', 'my $c = $$n[0]', 'my $c = $$n{a}', 'my $c = $n->[0]', 'my $c = $n->{a}',
  'my @c = @$n', 'my %c = %$n', 'my $c = $$n', 'my $c = &$n', 'my $c = $n->()', 'my $c = $n->$*', 'my @c = $n->@*', 'my %c = $n->%*', 'my $c = $#$n', 'my $c = $#{$n}', 'my $c = $n->$#*', 'my $c = scalar(@$n)',
  'my $c = scalar(%$n)', 'my $c = keys %$n', 'my @c = keys %$n', 'my @c = values %$n', 'my @c = each %$n', 'my $c = exists $n->{a}', 'my $c = exists $n->[0]', 'my $c = delete $n->{a}', 'my $c = delete $n->[0]', 'my @c = delete @$n{"a"}',
  'my @c = delete @$n[0]', 'push @$n, 1', 'my $c = pop @$n', 'my $c = shift @$n', 'unshift @$n, 1', 'my @c = splice(@$n, 0, 1)', 'my @c = reverse @$n', 'my @c = sort @$n', 'my $c = join(",", @$n)', 'my $c = "@$n"', 'my $c = "@$n[0]"', 'my $c = "@$n{a}"', 'my $c = "$$n[0]"', 'my $c = "$$n{a}"', 'my $c = "$$n"',
  'for my $e (@$n) { }', 'for my $e (@$n[0, 1]) { }', 'for my $e (@$n{"a"}) { }', 'my @c = map { $_ } @$n', 'my @c = grep { 1 } @$n', 'my @c = map { $_ } @$n[0]', 'my @c = grep { 1 } @$n{"a"}', 'my @c = map { $_ } %$n', 'f(@$n)', 'f(@$n[0])', 'f(@$n{"a"})', 'f(%$n)', 'f($$n)', 'f($n->[0])', 'f($n->{a})',
  '$n->[0] = 1', '$n->{a} = 1', '@$n = (1)', '%$n = (a => 1)', '$$n = 1', '@$n[0, 1] = (1, 2)', '@$n{"a", "b"} = (1, 2)', '$#$n = 0', '$n->[0]++', '$n->{a} .= "x"', '($n->[0], $n->[1]) = (1, 2)', 'my $c = $n->[0][0]', 'my $c = $n->{a}{b}', 'my $c = $n->[0]{a}', 'my $c = $n->{a}[0]',
  'my $c = @$n ? 1 : 0', 'my $c = %$n ? 1 : 0', 'if (@$n) { }', 'if (%$n) { }', 'my $c = defined $n->[0]', 'my $c = defined $n->{a}', 'my $c = defined $$n', 'my $c = \@$n', 'my $c = \%$n', 'my $c = \$$n', 'my $c = \&$n', 'my $c = \$n->[0]', 'my $c = \$n->{a}', 'my ($c) = @$n', 'my ($c) = %$n', 'my $c = () = @$n',
  'local $n->[0] = 1', 'local $n->{a} = 1', 'local @$n[0] = (1)', 'local @$n{"a"} = (1)', 'my $c = wantarray ? @$n : $n->[0]', 'my $c = *$n', 'my $c = *{$n}{ARRAY}', 'my $c = $n->method', 'my $c = $n->can("x")', 'my $c = $n->isa("K")', 'my $c = lc(@$n)', 'my $c = @$n + 0', 'my $c = @$n . ""',
);
sub f { }
for my $v (@vals) {
    my ($val, $k) = @$v;
    my $i = 0;
    for my $d (@derefs) {
        $i++;
        # the full cross is 10 x 115 x 3: keep strict+eval for all, and two more forms for every third
        print "use strict; sub f { } my \$n = $val; my \$v = eval { $d; 1 }; print defined \$v ? \"v\" : \"died\", \" \", ref(\$n) || (defined \$n ? \"plain\" : \"undef\"), \"\\n\";\n";
        if (($i + ord($k)) % 3 == 0) {
            print "no strict; sub f { } my \$n = $val; my \$v = eval { $d; 1 }; print defined \$v ? \"v\" : \"died\", \" \", ref(\$n) || (defined \$n ? \"plain\" : \"undef\"), \"\\n\";\n";
            print "use strict; sub f { } my \$n = $val; $d; print \"alive \", ref(\$n) || (defined \$n ? \"plain\" : \"undef\"), \"\\n\";\n";
        }
    }
}
# autovivification: what a read leaves behind
my @viv = (
  'my %h; my $c = $h{a}{b}; print join(",", sort keys %h), "\n";',
  'my %h; my $c = exists $h{a}{b}; print join(",", sort keys %h), "\n";',
  'my %h; my $c = defined $h{a}{b}{c}; print join(",", sort keys %h), "|", join(",", sort keys %{$h{a}}), "\n";',
  'my %h; my $c = $h{a}[0]; print ref($h{a}), "\n";',
  'my %h; my @c = @{$h{a}}; print exists $h{a} ? "viv" : "no", "\n";',
  'my %h; my @c = eval { @{$h{a}} }; print exists $h{a} ? "viv" : "no", "\n";',
  'use strict; my %h; my @c = eval { @{$h{a}} }; print exists $h{a} ? "viv" : "no", $@ ? "died" : "ok", "\n";',
  'use strict; my %h; for my $e (@{$h{a}}) { } print exists $h{a} ? "viv" : "no", "\n";',
  'use strict; my %h; my @c = map { $_ } @{$h{a}}; print exists $h{a} ? "viv" : "no", "\n";',
  'use strict; my %h; my @c = grep { $_ } @{$h{a}}; print exists $h{a} ? "viv" : "no", "\n";',
  'use strict; my %h; sub f { } f(@{$h{a}}); print exists $h{a} ? "viv" : "no", "\n";',
  'use strict; my %h; push @{$h{a}}, 1; print "@{$h{a}}\n";',
  'use strict; my %h; my $n = scalar(@{$h{a} || []}); print exists $h{a} ? "viv" : "no", "\n";',
  'use strict; my %h; my $n = eval { scalar(@{$h{a}}) }; print exists $h{a} ? "viv" : "no", defined $n ? $n : "u", "\n";',
  'use strict; my %h; my @k = eval { keys %{$h{a}} }; print exists $h{a} ? "viv" : "no", $@ ? "died" : "ok", "\n";',
  'use strict; my %h; my $c = eval { $#{$h{a}} }; print exists $h{a} ? "viv" : "no", $c // "u", "\n";',
  'use strict; my %h; my ($c) = eval { @{$h{a}}[0] }; print exists $h{a} ? "viv" : "no", $@ ? "died" : "ok", "\n";',
  'use strict; my %h; my ($c) = eval { @{$h{a}}{"k"} }; print exists $h{a} ? "viv" : "no", $@ ? "died" : "ok", "\n";',
  'use strict; my %h; my $c = eval { join ",", @{$h{a}} }; print exists $h{a} ? "viv" : "no", $@ ? "died" : "ok", "\n";',
  'use strict; my %h; my $c = eval { "@{$h{a}}" }; print exists $h{a} ? "viv" : "no", $@ ? "died" : "ok", "\n";',
  'use strict; my %h; delete $h{a}{b}; print exists $h{a} ? "viv" : "no", "\n";',
  'use strict; my %h; my $r = \$h{a}; print exists $h{a} ? "viv" : "no", "\n";',
  'use strict; my %h; my $r = \$h{a}{b}; print exists $h{a}{b} ? "viv" : "no", "\n";',
  'use strict; my %h; sub f { } f($h{a}); print exists $h{a} ? "viv" : "no", "\n";',
  'use strict; my %h; sub f { $_[0] = 1 } f($h{a}); print exists $h{a} ? "viv" : "no", "\n";',
  'use strict; my %h; sub f { my $x = $_[0] } f($h{a}{b}); print exists $h{a} ? "viv" : "no", exists $h{a}{b} ? "viv" : "no", "\n";',
  'use strict; my %h; for my $e ($h{a}) { } print exists $h{a} ? "viv" : "no", "\n";',
  'use strict; my %h; for my $e ($h{a}) { $e = 1 } print exists $h{a} ? "viv" : "no", "\n";',
  'use strict; my %h; my @c = map { $_ } $h{a}; print exists $h{a} ? "viv" : "no", "\n";',
  'use strict; my %h; my @c = @h{"a", "b"}; print scalar(keys %h), "\n";',
  'use strict; my %h; for (@h{"a", "b"}) { } print scalar(keys %h), "\n";',
  'use strict; my %h; sub f { } f(@h{"a", "b"}); print scalar(keys %h), "\n";',
  'use strict; my %h; my @c = map { $_ } @h{"a", "b"}; print scalar(keys %h), "\n";',
  'use strict; my %h; my $c = \@h{"a", "b"}; print scalar(keys %h), "\n";',
  'use strict; my %h; local $h{a}; print exists $h{a} ? "e" : "n", "\n";',
  'use strict; my %h; { local $h{a} = 1 } print exists $h{a} ? "e" : "n", "\n";',
  'use strict; my %h; { local @h{"a", "b"} } print scalar(keys %h), "\n";',
  'use strict; my @a; my $c = $a[5]; print scalar(@a), "\n";',
  'use strict; my @a; my $c = exists $a[5]; print scalar(@a), "\n";',
  'use strict; my @a; my $c = $a[5][0]; print scalar(@a), ref($a[5]), "\n";',
  'use strict; my @a; sub f { } f($a[5]); print scalar(@a), "\n";',
  'use strict; my @a; sub f { $_[0] = 1 } f($a[5]); print scalar(@a), "\n";',
  'use strict; my @a; for my $e ($a[5]) { } print scalar(@a), "\n";',
  'use strict; my @a; for my $e (@a[0, 5]) { } print scalar(@a), "\n";',
  'use strict; my @a; my @c = @a[0, 5]; print scalar(@a), "\n";',
  'use strict; my @a; my $r = \$a[5]; print scalar(@a), "\n";',
  'use strict; my @a; my @c = map { $_ } $a[5]; print scalar(@a), "\n";',
  'use strict; my @a; local $a[5]; print scalar(@a), "\n";',
  'use strict; my @a; { local $a[5] = 1 } print scalar(@a), "\n";',
  'use strict; my @a; $#a = 3; print scalar(@a), defined $a[0] ? "d" : "u", exists $a[0] ? "e" : "n", "\n";',
  'use strict; my @a = (1, 2, 3); delete $a[1]; print scalar(@a), exists $a[1] ? "e" : "n", defined $a[1] ? "d" : "u", "\n";',
  'use strict; my @a = (1, 2, 3); delete $a[2]; print scalar(@a), "\n";',
  'use strict; my $u; my $c = $u->[0]; print ref($u), "\n";',
  'use strict; my $u; my $c = $u->{a}; print ref($u), "\n";',
  'use strict; my $u; my $c = exists $u->{a}; print ref($u), "\n";',
  'use strict; my $u; my $c = $u->[0]{a}[1]; print ref($u), ref($u->[0]), ref($u->[0]{a}), "\n";',
  'use strict; my $u; for my $e (@$u) { } print ref($u) || "undef", "\n";',
  'use strict; my $u; sub f { } f(@$u); print ref($u) || "undef", "\n";',
  'use strict; my $u; my @c = map { $_ } @$u; print ref($u) || "undef", "\n";',
  'use strict; my $u; my @c = grep { $_ } @$u; print ref($u) || "undef", "\n";',
  'use strict; my $u; push @$u, 1; print ref($u), "@$u\n";',
  'use strict; my $u; my @k = keys %$u; print ref($u) || "undef", "\n";',
  'use strict; my $u; my @k = eval { values %$u }; print ref($u) || "undef", "\n";',
  'use strict; my $u; my $c = eval { scalar(@$u) }; print ref($u) || "undef", $@ ? "died" : "ok", "\n";',
  'use strict; my $u; my @c = eval { @$u }; print ref($u) || "undef", $@ ? "died" : "ok", "\n";',
  'use strict; my $u; my $c = eval { $$u }; print ref($u) || "undef", $@ ? "died" : "ok", "\n";',
  'use strict; my $u; $$u = 1; print ref($u), $$u, "\n";',
  'use strict; my $u; my $r = \@$u; print ref($u) || "undef", "\n";',
  'use strict; my $u; my $r = \$u->[0]; print ref($u) || "undef", scalar(@$u), "\n";',
  'use strict; my $u; my @c = eval { @$u[0, 1] }; print ref($u) || "undef", $@ ? "died" : "ok", "\n";',
  'use strict; my $u; my @c = eval { @$u{"a"} }; print ref($u) || "undef", $@ ? "died" : "ok", "\n";',
  'use strict; my $u; my $c = eval { "@$u" }; print ref($u) || "undef", $@ ? "died" : "ok", "\n";',
  'use strict; my $u; my $c = eval { $#$u }; print ref($u) || "undef", $c // "u", $@ ? "died" : "ok", "\n";',
  'use strict; my $u; my $c = eval { $#{$u} = 1; 1 }; print ref($u) || "undef", "\n";',
  'use strict; my $u; my $c = eval { delete $u->{a}; 1 }; print ref($u) || "undef", "\n";',
  'use strict; my $u; my $c = eval { local $u->{a} = 1; 1 }; print ref($u) || "undef", "\n";',
  'use strict; my $u; my $c = eval { my ($p) = @$u; 1 }; print ref($u) || "undef", $@ ? "died" : "ok", "\n";',
  'use strict; my $u; my $c = eval { if (@$u) { } 1 }; print ref($u) || "undef", $@ ? "died" : "ok", "\n";',
  'use strict; my $u; my $c = eval { my @s = sort @$u; 1 }; print ref($u) || "undef", $@ ? "died" : "ok", "\n";',
  'use strict; my $u; my $c = eval { my @s = reverse @$u; 1 }; print ref($u) || "undef", $@ ? "died" : "ok", "\n";',
  'use strict; my $u; my $c = eval { $u->(); 1 }; print ref($u) || "undef", $@ ? "died" : "ok", "\n";',
  'use strict; my $u; my $c = eval { $u->m; 1 }; print ref($u) || "undef", $@ ? "died" : "ok", "\n";',
  'use strict; my %h; my $c = eval { $h{a}->m; 1 }; print exists $h{a} ? "viv" : "no", $@ ? "died" : "ok", "\n";',
  'use strict; my %h; my $c = eval { $h{a}->(); 1 }; print exists $h{a} ? "viv" : "no", $@ ? "died" : "ok", "\n";',
  'use strict; my $o = {}; my $c = $o->{a}{b}{c}; print join(",", sort keys %$o), join(",", sort keys %{$o->{a}}), "\n";',
  'use strict; my $o = {}; if ($o->{a} && $o->{a}{b}) { } print scalar(keys %$o), "\n";',
  'use strict; my $o = {}; if ($o->{a}{b}) { } print scalar(keys %$o), "\n";',
  'use strict; my $o = {}; my $c = $o->{l}[0] // "d"; print ref($o->{l}), $c, "\n";',
  'use strict; my $o = {}; my @c = @{$o->{l} // []}; print exists $o->{l} ? "viv" : "no", "\n";',
  'use strict; my $o = {}; $o->{n}++; $o->{s} .= "a"; $o->{l}[2] = 1; $o->{h}{k} //= 5; print join(",", map { "$_=" . (ref $o->{$_} || $o->{$_}) } sort keys %$o), "\n";',
);
print "$_\n" for @viv;
