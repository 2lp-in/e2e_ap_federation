
  # #31 Scaffold Bookwyrm social reading test environment (closed)            
                                                                              
  @lumenpink created 2026-09-21 22:11                                         
                                                                              
  ### Context & Objective                                                     
                                                                              
  Provide an isolated Docker Compose environment to test federation with      
  Bookwyrm for social reading, book reviews, and reading progress updates.    
                                                                              
  ### Requirements                                                            
                                                                              
  1. Dedicated directory and compose file (tests/federation/bookwyrm/docker-  
  compose.yml) running Bookwyrm + postgres + redis.                           
  2. Caddy reverse proxy mapping bookwyrm.local and indieinabox.local.        
  3. Automated provisioning script to initialize a Bookwyrm user, publish a   
  book review, and test mutual follow and review activity ingestion.          
  4. Independent execution.                                                   

