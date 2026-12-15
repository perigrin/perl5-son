my %h = (a => 1); my $r = \$h{a}; $h{$_}++ for keys %h; print "$$r\n";
