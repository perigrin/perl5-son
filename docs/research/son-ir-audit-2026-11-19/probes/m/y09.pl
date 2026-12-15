"ab" =~ /(a)/; printf("%s %s\n", $1, scalar("b" =~ /(b)/));
