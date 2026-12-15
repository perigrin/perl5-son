our $x = "a"; sub f { $x = "z"; "b" } $x = $x . "@{[ f() ]}"; print "$x\n";
