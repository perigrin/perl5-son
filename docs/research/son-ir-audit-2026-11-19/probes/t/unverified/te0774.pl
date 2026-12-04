my $x = 1; my $z = 5; my $r = \$x; sub c { $r = \$z; "c" } print sprintf("%s|%s", $$r, c()), "\n";
