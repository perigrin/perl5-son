my $x = 0; my $f; $f = sub { my $n = shift; $x += $n; $f->($n - 1) if $n > 0 }; $f->(3); print "$x\n";
