my %h = (a => 1); my $f = sub { $h{a} = 5; 0 }; my $y = $h{a} + $f->(); print "$y\n";
