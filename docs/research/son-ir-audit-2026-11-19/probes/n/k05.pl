my $x = 1; my $f = sub { $x = 10; 0 }; my @l = ($x, $f->()); print "@l\n";
