my $x = 1; my $r = \$x; sub c { $x = 9; "c" } print sprintf("%s|%s", $$r, c()), "\n";
