our $x = "ab"; sub f { $x = "qrs"; 1 } $x = substr($x, f()); print "[$x]\n";
