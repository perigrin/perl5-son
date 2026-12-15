my $s = "a"; my $r = \$s; $$r = $$r . ($$r =~ s/a/z/); print "$s\n";
