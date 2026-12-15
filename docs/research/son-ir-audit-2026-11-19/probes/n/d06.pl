my $s = 1; my $r = \$s; sub f { $$r = 10; 2 } $$r = $$r + f(); print "$s\n";
