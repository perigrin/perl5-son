my $s = "a"; my $r = \$s; $$r = $$r . ($$r =~ tr/a/z/); print "$s\n";
