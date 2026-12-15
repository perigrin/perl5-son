our $s = "abc"; my $y = substr($s, 0, 1) . ($s = "xyz"); print "$y\n";
