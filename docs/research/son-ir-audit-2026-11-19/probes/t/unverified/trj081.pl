sub k { $_[0]++ if @_ } my @a = (1, 2); k(@a); k(); print "@a\n";
