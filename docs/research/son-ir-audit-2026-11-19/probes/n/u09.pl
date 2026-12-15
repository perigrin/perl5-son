my $s = "a"; my $r = \$s; $$r = $$r . ++$$r; print "$s\n";
