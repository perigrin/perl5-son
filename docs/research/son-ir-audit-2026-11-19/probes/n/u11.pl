my $s = "a"; my $r = \$s; sub f { $_[0] = "z"; "b" } $$r = $$r . f($$r); print "$s\n";
