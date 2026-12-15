our $x = 1; { local $x = 5; $x++ } print "$x\n";
