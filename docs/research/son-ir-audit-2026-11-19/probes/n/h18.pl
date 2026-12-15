my @a = (1, 2, 3); my $r = \$a[2]; splice(@a, 0, 1); $a[1] = 8; print "$$r\n";
