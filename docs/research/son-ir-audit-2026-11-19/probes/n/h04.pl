my %h = (a => 1); my $r = \$h{a}; delete $h{a}; $h{a} = 3; print "$$r\n";
