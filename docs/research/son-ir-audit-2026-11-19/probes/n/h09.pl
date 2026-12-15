my @a = (1); my $r = \$a[0]; $#a = -1; $a[0] = 5; print "$$r\n";
