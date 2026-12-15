our $x = 1; sub f { $x = 5; 2 } return_test(); sub return_test { my @r = ($x) x f(); print "@r\n" }
