my $x = "a"; sub c { $x =~ /a/g; "c" } for my $e (pos($x)) { c(); print $e // "u", "\n" }
