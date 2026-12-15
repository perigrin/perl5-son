my $s = "a"; my $r = \$s; my $f = sub { $$r = "z"; "b" }; $$r = $$r . $f->(); print "$s\n";
