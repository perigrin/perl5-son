my %h = (a => 1); for (@h{"a"}) { $_ = 5 } print "$h{a}\n";
