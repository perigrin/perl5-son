our %h = (a => 1); sub f { $h{a} = 9; "x" } my $s = join(",", %h, f()); print "$s\n";
