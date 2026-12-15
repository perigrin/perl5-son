my @a = (1); my $r = \$a[0]; for my $e (@a) { $$r = 9; print $e } print "\n";
