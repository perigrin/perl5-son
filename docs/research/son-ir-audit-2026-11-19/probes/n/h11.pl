my @a; my $r = \$a[1]; $$r = 4; print scalar(@a), "$a[1]\n";
