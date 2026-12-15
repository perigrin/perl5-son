my @a = ("a"); sub f { $a[0] = "z"; "b" } $a[0] = $a[0] . f(); print "@a\n";
