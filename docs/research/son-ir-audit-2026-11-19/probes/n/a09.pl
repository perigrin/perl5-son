sub f { $_[0]++ } my @a = (1); f($a[0]); f(@a); print "@a\n";
