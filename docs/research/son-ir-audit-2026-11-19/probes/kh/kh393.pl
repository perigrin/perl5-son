my %h = (k => sub { print "[$_]" }); sub run { $h{k}->() for 1, 2 } run(); print "\n";
