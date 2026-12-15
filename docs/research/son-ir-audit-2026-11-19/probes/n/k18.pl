my $x = 1; my $f = sub { $x = 3; 1 }; if ($f->() && $x == 3) { print "y\n" } else { print "n\n" }
