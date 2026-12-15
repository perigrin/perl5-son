eval { eval { die "in\n" }; print "a:$@"; die "out\n" }; print "b:$@";
