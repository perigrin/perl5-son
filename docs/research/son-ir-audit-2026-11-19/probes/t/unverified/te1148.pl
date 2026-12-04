my $x = 1; my @q = (\$x); sub c { $x = 9; "c" } print sprintf("%s|%s", ${$q[0]}, c()), "\n";
