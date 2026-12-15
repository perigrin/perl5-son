our $x = "abc"; my $y = $x . ($x =~ tr/a-c/A-C/); print "$y\n";
