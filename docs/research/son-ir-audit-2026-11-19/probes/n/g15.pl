our $x = "a"; sub P::m { $x = "z"; "b" } my $m = P->can("m"); $x = $x . $m->(); print "$x\n";
