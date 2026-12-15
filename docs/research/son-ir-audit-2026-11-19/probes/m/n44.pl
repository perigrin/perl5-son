sub f { $_[0] .= "x" } my @a = ("a", "b"); f($_) for @a; print "@a\n";
