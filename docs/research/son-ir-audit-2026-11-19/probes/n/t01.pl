our @a = ("a"); $a[0] = $a[0] . ($a[0] =~ tr/a/z/); print "@a\n";
