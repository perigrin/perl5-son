my $z = 0; my $x = 1; my $r = eval { $x++; 1 / $z }; print "$x ", ($@ ? "e" : "n"), "\n";
