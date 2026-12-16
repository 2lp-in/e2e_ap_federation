
  # #26 test(interop): scaffold isolated Docker interop test harness for      
  Misskey (closed)                                                            
                                                                              
  @lumenpink created 2026-09-21 22:10                                         
                                                                              
  ### Context & Objective                                                     
                                                                              
  Provide an isolated, lightweight Docker Compose test environment dedicated  
  solely to testing bidirectional federation between Indieinabox and Misskey. 
                                                                              
  ### Requirements                                                            
                                                                              
  1. Dedicated directory and compose file (tests/federation/misskey/docker-   
  compose.yml) running Misskey (web + postgres + redis) alongside indieinabox.
  2. Caddy reverse proxy mapping misskey.local and indieinabox.local.         
  3. Automated provisioning script to initialize test user on Misskey and test
  follow, post delivery, renotes, and emoji reactions.                        
  4. Independent execution without starting other containers.                 

