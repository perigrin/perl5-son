my $r = { k => "a" }; sub f { $r->{k} = "z"; "b" } $r->{k} = $r->{k} . f(); print "$r->{k}\n";
