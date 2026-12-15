our %h = (k => 1); my $r = \%h; my $y = $h{k} . ($r->{k} = 2); print "$y\n";
