
  # #30 Create Lemmy community federation Docker harness (closed)             
                                                                              
  @lumenpink created 2026-09-21 22:11                                         
                                                                              
  ### Context & Objective                                                     
                                                                              
  Provide an isolated Docker Compose environment to test federation with Lemmy
  community forums following FEP-1b12 and ActivityStreams group standards.    
                                                                              
  ### Requirements                                                            
                                                                              
  1. Dedicated directory and compose file (tests/federation/lemmy/docker-     
  compose.yml) running Lemmy backend + UI + postgres.                         
  2. Caddy reverse proxy mapping lemmy.local and indieinabox.local.           
  3. Automated provisioning script to initialize a Lemmy community, post      
  topics, receive comments, and test voting integration.                      
  4. Independent execution.                                                   

