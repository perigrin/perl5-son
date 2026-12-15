our $x = "a"; sub P::m { $x = "z"; "b" } my $o = bless {}, "P"; $x = $x . $o->m; print "$x\n";
