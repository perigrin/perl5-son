my @a = ('a', 'b'); my @o; for (@a) { (my $x = $_) .= 'z'; push @o, $x } print "@o @a\n";
